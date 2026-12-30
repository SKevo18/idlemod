package archive

import (
	"bytes"
	"compress/flate"
	"encoding/binary"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"os"
)

// zipKey covers the whole ZIP file. A byte's key depends on its position in the file.
var zipKey = [13]byte{0x0C, 0x38, 0x4E, 0x41, 0x0C, 0x2B, 0x70, 0xB2, 0xD4, 0x04, 0x4C, 0x20, 0x6F}

const (
	localMagic    = "PK\x03\x04"
	centralMagic  = "PK\x01\x02"
	endMagic      = "PK\x05\x06"
	localSize     = 30
	centralSize   = 46
	endSize       = 22
	checksumSize  = 4
	methodStore   = 0
	methodDeflate = 8
	zipVersion    = 20
	dosEpoch      = 1<<5 | 1 // 1 January 1980
)

// zipLayout is a ZIP file. With a key, the whole file is encrypted and a checksum of the encrypted bytes follows.
type zipLayout struct{ keyed bool }

func applyKey(data []byte, position int64) {
	k := int(position % int64(len(zipKey)))
	for i := range data {
		data[i] ^= zipKey[k]
		if k++; k == len(zipKey) {
			k = 0
		}
	}
}

func (l zipLayout) readAt(r io.ReaderAt, offset, size int64) ([]byte, error) {
	data := make([]byte, size)
	if _, err := r.ReadAt(data, offset); err != nil {
		return nil, err
	}
	if l.keyed {
		applyKey(data, offset)
	}
	return data, nil
}

// directory returns the central directory and its offset.
func (l zipLayout) directory(r io.ReaderAt, size int64) ([]byte, int64, error) {
	endOffset := size - endSize
	if l.keyed {
		endOffset -= checksumSize
	}
	if endOffset < 0 {
		return nil, 0, io.ErrUnexpectedEOF
	}
	end, err := l.readAt(r, endOffset, endSize)
	if err != nil {
		return nil, 0, err
	}
	length, offset := int64(binary.LittleEndian.Uint32(end[12:])), int64(binary.LittleEndian.Uint32(end[16:]))
	if string(end[:4]) != endMagic || offset+length > endOffset {
		return nil, 0, errors.New("no ZIP directory at the end of the archive")
	}
	directory, err := l.readAt(r, offset, length)
	return directory, offset, err
}

func (l zipLayout) read(f *os.File, size int64) ([]Entry, error) {
	directory, _, err := l.directory(f, size)
	if err != nil {
		return nil, err
	}
	var entries []Entry
	for len(directory) > 0 {
		if len(directory) < centralSize || string(directory[:4]) != centralMagic {
			return nil, errors.New("damaged ZIP directory")
		}
		nameSize := int(binary.LittleEndian.Uint16(directory[28:]))
		length := centralSize + nameSize +
			int(binary.LittleEndian.Uint16(directory[30:])) + int(binary.LittleEndian.Uint16(directory[32:]))
		if len(directory) < length {
			return nil, errors.New("damaged ZIP directory")
		}
		record := directory[:length]
		directory = directory[length:]

		localOffset := int64(binary.LittleEndian.Uint32(record[42:]))
		local, err := l.readAt(f, localOffset, localSize)
		if err != nil {
			return nil, err
		}
		raw := record[centralSize:][:nameSize]
		entries = append(entries, Entry{
			Name:   decodeName(raw),
			raw:    raw,
			record: record,
			offset: localOffset + localSize +
				int64(binary.LittleEndian.Uint16(local[26:])) + int64(binary.LittleEndian.Uint16(local[28:])),
			size: int64(binary.LittleEndian.Uint32(record[20:])),
		})
	}
	return entries, nil
}

func (l zipLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	if l.keyed {
		applyKey(stored, e.offset)
	}
	switch method := binary.LittleEndian.Uint16(e.record[10:]); method {
	case methodStore:
		return stored, nil
	case methodDeflate:
		content := make([]byte, binary.LittleEndian.Uint32(e.record[24:]))
		if _, err := io.ReadFull(flate.NewReader(bytes.NewReader(stored)), content); err != nil {
			return nil, err
		}
		if crc32.ChecksumIEEE(content) != binary.LittleEndian.Uint32(e.record[16:]) {
			return nil, errors.New("wrong checksum")
		}
		return content, nil
	default:
		return nil, fmt.Errorf("unknown compression method %d", method)
	}
}

func (l zipLayout) build(a *Archive, changes []change) ([]Part, error) {
	im := &Image{}
	var next int64
	var checksum uint32
	if a != nil {
		var err error
		if _, next, err = l.directory(a.file, a.size); err != nil {
			return nil, err
		}
		im.base = a.file
		im.add(Piece{Size: next})
		if l.keyed {
			if checksum, err = sumRange(a.file, next); err != nil {
				return nil, err
			}
		}
	}
	// add takes plain bytes and stores them under the key, if there is one.
	add := func(data []byte) {
		if l.keyed {
			applyKey(data, next)
			checksum += signedSum(data)
		}
		im.add(dataPiece(data))
		next += int64(len(data))
	}

	sameName := func(name string) string { return name }
	entries, err := a.merge(changes, sameName, func(e *Entry, f File) error {
		content, err := f.bytes()
		if err != nil {
			return err
		}
		local, central, err := zipRecords(e.raw, content, next)
		if err != nil {
			return err
		}
		e.record = central
		add(local)
		return nil
	})
	if err != nil {
		return nil, err
	}

	var directory []byte
	for _, e := range entries {
		directory = append(directory, e.record...)
	}
	end := make([]byte, endSize)
	copy(end, endMagic)
	binary.LittleEndian.PutUint16(end[8:], uint16(len(entries)))
	binary.LittleEndian.PutUint16(end[10:], uint16(len(entries)))
	binary.LittleEndian.PutUint32(end[12:], uint32(len(directory)))
	binary.LittleEndian.PutUint32(end[16:], uint32(next))
	add(append(directory, end...))
	if l.keyed {
		im.add(dataPiece(binary.LittleEndian.AppendUint32(nil, checksum)))
	}
	return []Part{{Image: im}}, nil
}

// zipRecords returns the local header with the compressed content, and the record for the central directory.
func zipRecords(name, content []byte, offset int64) (local, central []byte, err error) {
	var packed bytes.Buffer
	w, err := flate.NewWriter(&packed, flate.BestCompression)
	if err != nil {
		return nil, nil, err
	}
	if _, err := w.Write(content); err != nil {
		return nil, nil, err
	}
	if err := w.Close(); err != nil {
		return nil, nil, err
	}

	// The fields that both records share, from the required version to the length of the extra field.
	shared := make([]byte, 26)
	binary.LittleEndian.PutUint16(shared[0:], zipVersion)
	binary.LittleEndian.PutUint16(shared[4:], methodDeflate)
	binary.LittleEndian.PutUint16(shared[8:], dosEpoch)
	binary.LittleEndian.PutUint32(shared[10:], crc32.ChecksumIEEE(content))
	binary.LittleEndian.PutUint32(shared[14:], uint32(packed.Len()))
	binary.LittleEndian.PutUint32(shared[18:], uint32(len(content)))
	binary.LittleEndian.PutUint16(shared[22:], uint16(len(name)))

	local = append([]byte(localMagic), shared...)
	local = append(local, name...)
	local = append(local, packed.Bytes()...)

	central = append([]byte(centralMagic), zipVersion, 0)
	central = append(central, shared...)
	central = append(central, make([]byte, 10)...) // comment, disk and attributes
	central = binary.LittleEndian.AppendUint32(central, uint32(offset))
	central = append(central, name...)
	return local, central, nil
}

// The checksum is the sum of all bytes as signed numbers.
func signedSum(data []byte) uint32 {
	var sum uint32
	for _, b := range data {
		sum += uint32(int8(b))
	}
	return sum
}

func sumRange(r io.ReaderAt, size int64) (uint32, error) {
	var sum uint32
	buffer := make([]byte, 1<<20)
	section := io.NewSectionReader(r, 0, size)
	for {
		n, err := section.Read(buffer)
		sum += signedSum(buffer[:n])
		if err == io.EOF {
			return sum, nil
		}
		if err != nil {
			return 0, err
		}
	}
}
