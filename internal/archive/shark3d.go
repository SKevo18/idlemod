package archive

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"maps"
	"math"
	"os"
	"slices"
	"strings"
)

const (
	sharkMagic     = "shark3d_packstream_ident\x00164x12\x00"
	sharkBlockSize = 4096
	sharkPlainSize = sharkBlockSize - 4 // of a block, without its checksum
	sharkStart     = 24                 // of the first file, behind the three numbers at the start of the stream
	sharkMark      = 0xFF               // in front of every index entry
	sharkZlib      = 2                  // the way in which all files are stored
	sharkMaxSize   = math.MaxInt32      // the game calculates the size of the stream with 32 bits
)

// sharkLayout has a header block, then a stream in blocks. Every block is encoded with sharkCode and ends with a
// checksum. The header has the size of the blocks and of the stream. Numbers of a fixed size are big-endian.
//
// The stream starts with the offset of the index, the offset of its end and the offset of the first file. Every file is
// a zlib stream behind a small header, see sharkFileHeader. A header without a name follows the last file. The index is
// sorted by name. An entry is a mark, the name with a zero byte, a byte for the type, the offset and the stored size.
type sharkLayout struct{}

// sharkRange returns the blocks with a range of the stream as offset and size in the archive.
func sharkRange(start, end, archiveSize int64) (offset, size int64) {
	offset = sharkBlockSize * (1 + start/sharkPlainSize)
	stop := sharkBlockSize * (1 + (end+sharkPlainSize-1)/sharkPlainSize)
	return offset, min(stop, archiveSize) - offset
}

// readShark returns a range of the stream.
func readShark(f *os.File, archiveSize, start, end int64) ([]byte, error) {
	offset, size := sharkRange(start, end, archiveSize)
	if start < 0 || end < start || end > archiveSize || size < 0 {
		return nil, errors.New("the archive is damaged")
	}
	stored := make([]byte, size)
	if _, err := f.ReadAt(stored, offset); err != nil {
		return nil, err
	}
	return sharkDecode(stored, start, end)
}

// sharkDecode returns a range of the stream from the blocks that sharkRange returns for it. It reuses their memory.
func sharkDecode(stored []byte, start, end int64) ([]byte, error) {
	number := start / sharkPlainSize
	skip := start % sharkPlainSize
	content := stored[:0]
	for block := range slices.Chunk(stored, sharkBlockSize) {
		if len(block) <= 4 {
			break
		}
		plain := block[:len(block)-4]
		checksum := binary.BigEndian.Uint32(block[len(plain):])
		sharkSwap(plain)
		if sharkChecksum(plain, number) != checksum {
			return nil, fmt.Errorf("block %d has the wrong checksum", number)
		}
		content = append(content, plain...)
		number++
	}
	if skip+end-start > int64(len(content)) {
		return nil, io.ErrUnexpectedEOF
	}
	return content[skip:][:end-start], nil
}

// sharkEncode returns the content as blocks, of which the first one has the given number.
func sharkEncode(content []byte, number int64) []byte {
	stored := make([]byte, 0, len(content)+4*(len(content)/sharkPlainSize+1))
	for plain := range slices.Chunk(content, sharkPlainSize) {
		checksum := sharkChecksum(plain, number)
		stored = append(stored, plain...)
		sharkSwap(stored[len(stored)-len(plain):])
		stored = binary.BigEndian.AppendUint32(stored, checksum)
		number++
	}
	return stored
}

// sharkChecksum is Adler-32 that starts with the number of the block.
func sharkChecksum(plain []byte, number int64) uint32 {
	const mod = 65521
	a, b := uint32(number)&0xFFFF, uint32(number)>>16
	for part := range slices.Chunk(plain, 5000) { // so that b does not overflow
		for _, c := range part {
			a += uint32(c)
			b += a
		}
		a %= mod
		b %= mod
	}
	return b<<16 | a
}

func (sharkLayout) read(f *os.File, size int64) ([]Entry, error) {
	head := make([]byte, 56)
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	numbers := head[len(sharkMagic):]
	if binary.BigEndian.Uint64(numbers) != sharkBlockSize || binary.BigEndian.Uint64(numbers[16:]) != sharkBlockSize ||
		binary.BigEndian.Uint64(numbers[8:]) != uint64(size-sharkBlockSize) {
		return nil, errors.New("the header does not fit the archive")
	}
	head, err := readShark(f, size, 0, sharkStart)
	if err != nil {
		return nil, err
	}
	start, end := int64(binary.BigEndian.Uint64(head)), int64(binary.BigEndian.Uint64(head[8:]))
	index, err := readShark(f, size, start, end)
	if err != nil {
		return nil, fmt.Errorf("read the index: %w", err)
	}

	var entries []Entry
	for len(index) > 0 {
		raw, record, ok := bytes.Cut(index[1:], []byte{0})
		if index[0] != sharkMark || !ok || len(raw) == 0 || len(record) == 0 {
			return nil, errors.New("the index is damaged")
		}
		name := strings.ReplaceAll(decodeName(raw), `\`, "/")
		if record[0] != sharkZlib {
			return nil, fmt.Errorf("%s has the type %d, which is not supported", name, record[0])
		}
		offset, stored, n := sharkPosition(record)
		if n == 0 || offset < sharkStart || offset+stored > start {
			return nil, fmt.Errorf("%s has a damaged index entry", name)
		}
		e := Entry{Name: name, raw: raw, record: record[:n]}
		e.offset, e.size = sharkRange(offset, offset+stored, size)
		entries = append(entries, e)
		index = record[n:]
	}
	return entries, nil
}

// sharkPosition returns the offset and size in the stream, and the length of the record. The length is 0 if the record
// is damaged.
func sharkPosition(record []byte) (offset, size int64, length int) {
	offset, n := sharkNumber(record[1:])
	size, m := sharkNumber(record[1+n:])
	if n == 0 || m == 0 {
		return 0, 0, 0
	}
	return offset, size, 1 + n + m
}

// sharkNumber reads a number with 7 bits per byte, of which the last one has the highest bit set. It returns the number
// and its length, which is 0 if the number is damaged.
func sharkNumber(data []byte) (int64, int) {
	var v int64
	for i, b := range data[:min(len(data), 8)] {
		v |= int64(b&0x7F) << (7 * i)
		if b >= 0x80 {
			return v, i + 1
		}
	}
	return 0, 0
}

func appendSharkNumber(data []byte, v int64) []byte {
	// The game searches for the mark in the index, so that the last byte must not be equal to it.
	for v >= sharkMark&0x7F {
		data = append(data, byte(v&0x7F))
		v >>= 7
	}
	return append(data, byte(v)|0x80)
}

func (sharkLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	offset, size, _ := sharkPosition(e.record)
	packed, err := sharkDecode(stored, offset, offset+size)
	if err != nil {
		return nil, err
	}
	r, err := zlib.NewReader(bytes.NewReader(packed))
	if err != nil {
		return nil, err
	}
	return io.ReadAll(r)
}

// sharkBlocks are the blocks of the original archive that change, without their encoding.
type sharkBlocks struct {
	archive *Archive
	changed map[int64][]byte
}

func (b *sharkBlocks) block(number int64) ([]byte, error) {
	if block, ok := b.changed[number]; ok {
		return block, nil
	}
	size := b.archive.size
	streamSize := (size/sharkBlockSize-1)*sharkPlainSize + max(size%sharkBlockSize-4, 0)
	start := number * sharkPlainSize
	block, err := readShark(b.archive.file, size, start, min(start+sharkPlainSize, streamSize))
	if err == nil {
		b.changed[number] = block
	}
	return block, err
}

// hide changes the name in front of a replaced file. The game reads the header behind the last file that it read, and
// takes the file from there without a look into the index if it has the name that the game wants next.
func (b *sharkBlocks) hide(e *Entry) error {
	offset, size, _ := sharkPosition(e.record)
	start := offset - int64(len(sharkFileHeader(e.raw, size)))
	if start < sharkStart {
		return fmt.Errorf("%s has a damaged index entry", e.Name)
	}
	block, err := b.block(start / sharkPlainSize)
	if err != nil {
		return err
	}
	if at := start % sharkPlainSize; at < int64(len(block)) {
		block[at] = 1
	}
	return nil
}

// addTo adds the blocks up to the given one to the image, with the unchanged ones between them.
func (b *sharkBlocks) addTo(im *Image, last int64) {
	var done int64
	for _, number := range slices.Sorted(maps.Keys(b.changed)) {
		if number > last {
			break
		}
		im.add(Piece{Offset: sharkBlockSize * (1 + done), Size: sharkBlockSize * (number - done)})
		im.add(dataPiece(sharkEncode(b.changed[number], number)))
		done = number + 1
	}
}

func (sharkLayout) build(a *Archive, changes []change) ([]Part, error) {
	im := &Image{}
	blocks := &sharkBlocks{archive: a, changed: map[int64][]byte{}}
	next := int64(sharkStart)
	if a == nil {
		blocks.changed[0] = make([]byte, sharkStart)
	} else {
		im.base = a.file
		for _, e := range a.entries {
			offset, size, _ := sharkPosition(e.record)
			next = max(next, offset+size)
		}
	}
	first, err := blocks.block(0)
	if err != nil {
		return nil, err
	}
	last := next / sharkPlainSize
	if _, err := blocks.block(last); err != nil {
		return nil, err
	}

	var added []byte // the stream behind the original files
	toRaw := func(name string) string { return name }
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		if len(e.raw) == 0 || bytes.IndexByte(e.raw, sharkMark) >= 0 {
			return errors.New("the format cannot store this name")
		}
		if a != nil && a.Has(e.Name) {
			if err := blocks.hide(&a.entries[a.byName[strings.ToLower(e.Name)]]); err != nil {
				return err
			}
		}
		content, err := f.bytes()
		if err != nil {
			return err
		}
		packed, err := sharkPack(content)
		if err != nil {
			return err
		}
		size := int64(len(packed))
		added = append(added, sharkFileHeader(e.raw, size)...)
		e.record = appendSharkNumber([]byte{sharkZlib}, next+int64(len(added)))
		e.record = appendSharkNumber(e.record, size)
		added = append(added, packed...)
		return nil
	})
	if err != nil {
		return nil, err
	}
	added = append(added, sharkFileHeader(nil, 0)...)
	start := next + int64(len(added))
	added = appendSharkIndex(added, entries)
	end := next + int64(len(added))
	binary.BigEndian.PutUint64(first, uint64(start))
	binary.BigEndian.PutUint64(first[8:], uint64(end))
	binary.BigEndian.PutUint64(first[16:], sharkStart)

	size := end + 4*((end+sharkPlainSize-1)/sharkPlainSize)
	if size > sharkMaxSize {
		return nil, fmt.Errorf("the archive would have %d bytes, the game reads at most %d", size, sharkMaxSize)
	}
	// All blocks from the last one are new.
	blocks.changed[last] = append(blocks.changed[last][:next%sharkPlainSize], added...)
	im.add(dataPiece(sharkHeader(size)))
	blocks.addTo(im, last)
	return []Part{{Image: im}}, nil
}

// sharkHeader returns the first block of an archive with a stream of the given size.
func sharkHeader(size int64) []byte {
	head := make([]byte, sharkBlockSize)
	copy(head, sharkMagic)
	numbers := head[len(sharkMagic):]
	binary.BigEndian.PutUint64(numbers, sharkBlockSize)
	binary.BigEndian.PutUint64(numbers[8:], uint64(size))
	binary.BigEndian.PutUint64(numbers[16:], sharkBlockSize)
	return head
}

func sharkPack(content []byte) ([]byte, error) {
	var packed bytes.Buffer
	w := zlib.NewWriter(&packed)
	if _, err := w.Write(content); err != nil {
		return nil, err
	}
	if err := w.Close(); err != nil {
		return nil, err
	}
	return packed.Bytes(), nil
}

// appendSharkIndex sorts the entries like the game, which searches for a name by halves and compares its bytes.
func appendSharkIndex(data []byte, entries []Entry) []byte {
	slices.SortStableFunc(entries, func(x, y Entry) int { return bytes.Compare(x.raw, y.raw) })
	for _, e := range entries {
		data = append(data, sharkMark)
		data = append(data, e.raw...)
		data = append(data, 0)
		data = append(data, e.record...)
	}
	return data
}

// sharkFileHeader returns the header in front of a file, which is its name with a zero byte, its type and stored size.
func sharkFileHeader(raw []byte, size int64) []byte {
	header := append(slices.Clone(raw), 0)
	if len(raw) == 0 {
		return append(header, 0, 0x80)
	}
	return appendSharkNumber(append(header, sharkZlib), size)
}

// sharkSwap encodes and decodes, as every pair in the table swaps two bytes.
func sharkSwap(data []byte) {
	for i, b := range data {
		data[i] = sharkCode[b]
	}
}

const sharkCode = "" +
	"\x9f\xf0\xeb\x2d\xc9\x67\x69\xa2\x72\xb5\x53\xb9\x3a\xab\x2f\x99" +
	"\x83\x3c\xec\x9c\x73\xb7\x50\x6a\x87\x88\x7f\x4f\x45\x25\x5a\x75" +
	"\x30\x89\x92\xc4\xea\x1d\x54\x8f\xfc\xff\xa5\x64\xc0\x03\xd8\x0e" +
	"\x20\x96\x48\xa8\xfe\x66\xa9\xdf\x91\xf7\x0c\x4d\x11\xd5\x80\x68" +
	"\x4c\xb2\xb0\xe2\x5c\x1c\xce\xf9\x32\xda\xc5\x95\x40\x3b\xba\x1b" +
	"\x16\xaf\x8e\x0a\x26\x98\x6d\xb1\xd0\x8b\x1e\xb8\x44\xfa\xcd\x86" +
	"\xa3\x9a\xc2\xa7\x2b\x8c\x35\x05\x3f\x06\x17\xf5\x84\x56\xc1\xf6" +
	"\xfb\xc6\x08\x14\xca\x1f\xee\xf4\xe0\xdc\xbb\x7e\x85\xcc\x7b\x1a" +
	"\x3e\xd9\x90\x10\x6c\x7c\x5f\x18\x19\x21\x9e\x59\x65\xed\x52\x27" +
	"\x82\x38\x22\xb3\xbf\x4b\x31\xf1\x55\x0f\x61\xd3\x13\xa4\x8a\x00" +
	"\xe6\xb6\x07\x60\x9d\x2a\xe9\x63\x33\x36\xf3\x0d\xfd\xd7\xe4\x51" +
	"\x42\x57\x41\x93\xcb\x09\xa1\x15\x5b\x0b\x4e\x7a\xe7\xc3\xd4\x94" +
	"\x2c\x6e\x62\xbd\x23\x4a\x71\xf8\xd1\x04\x74\xb4\x7d\x5e\x46\xf2" +
	"\x58\xc8\xdd\x9b\xbe\x3d\xe8\xad\x2e\x81\x49\xe1\x79\xd2\xe3\x37" +
	"\x78\xdb\x43\xde\xae\xef\xa0\xbc\xd6\xa6\x24\x02\x12\x8d\x76\xe5" +
	"\x01\x97\xcf\xaa\x77\x6b\x6f\x39\xc7\x47\x5d\x70\x28\xac\x34\x29"
