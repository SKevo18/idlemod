package archive

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math/bits"
	"os"
	"strings"
)

const (
	driveHeaderSize = 0x4C
	driveFile       = 3 // the types of the records
	driveFolder     = 4
	driveNameSize   = 0x40
	driveFileSize   = 0x58 // the bytes of a file record that only files have
	driveCompressed = 1
)

// driveLayout has a title, the size of the archive and the offset of the index, then zlib streams, then the index.
//
// The index is a tree with a record for every folder and file. A record has its type, its size and the offsets of the
// records before and behind it, then the encrypted offsets of its neighbours in the folder, its parent and its first
// child, and then its encrypted name. A file also has flags, a time, the stored size, the size and the offset.
type driveLayout struct {
	title      string
	folderSize int // the bytes of a folder record that only folders have, which start with the name
}

func (l driveLayout) matches(head []byte) bool {
	return strings.HasPrefix(string(head), l.title+"\x00")
}

func (driveLayout) read(f *os.File, size int64) ([]Entry, error) {
	head := make([]byte, driveHeaderSize)
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	start := int64(binary.LittleEndian.Uint32(head[0x48:]))
	if int64(binary.LittleEndian.Uint32(head[0x44:])) != size || start > size {
		return nil, errors.New("the archive does not have the size in its header")
	}
	index := make([]byte, size-start)
	if _, err := f.ReadAt(index, start); err != nil {
		return nil, err
	}

	var entries []Entry
	folders := map[uint32]string{0: ""} // offset of the record to the path with a slash at the end
	for position := uint32(start); len(index) > 0; {
		if len(index) < 0x20 {
			return nil, errors.New("damaged index")
		}
		kind, length := binary.LittleEndian.Uint32(index), binary.LittleEndian.Uint32(index[4:])
		if length <= 0x20 || int64(length) > int64(len(index)) || kind == driveFile && length != 0x20+driveFileSize {
			return nil, errors.New("damaged index")
		}
		links, body := index[0x10:0x20], index[0x20:length]
		index = index[length:]
		decryptRecord(links)
		decryptRecord(body)
		raw, _, _ := bytes.Cut(body[:min(len(body), driveNameSize)], []byte{0})
		folder, ok := folders[binary.LittleEndian.Uint32(links[8:])]
		if !ok {
			return nil, errors.New("damaged index")
		}
		name := folder + decodeName(raw)
		switch kind {
		case driveFolder:
			folders[position] = name + "/"
		case driveFile:
			entries = append(entries, Entry{
				Name:   name,
				record: body,
				size:   int64(binary.LittleEndian.Uint32(body[0x4C:])),
				offset: int64(binary.LittleEndian.Uint32(body[0x54:])),
			})
		default:
			return nil, errors.New("damaged index")
		}
		position += length
	}
	return entries, nil
}

func (driveLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	if binary.LittleEndian.Uint32(e.record[0x40:])&driveCompressed == 0 {
		return stored, nil
	}
	r, err := zlib.NewReader(bytes.NewReader(stored))
	if err != nil {
		return nil, err
	}
	content, err := io.ReadAll(r)
	if err != nil {
		return nil, err
	}
	if len(content) != int(binary.LittleEndian.Uint32(e.record[0x50:])) {
		return nil, errors.New("wrong size")
	}
	return content, nil
}

func (l driveLayout) build(a *Archive, changes []change) ([]Part, error) {
	head := make([]byte, driveHeaderSize)
	copy(head, l.title)
	binary.LittleEndian.PutUint32(head[0x40:], 0x100)

	im := &Image{}
	next := int64(driveHeaderSize)
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		im.base = a.file
		next = int64(binary.LittleEndian.Uint32(head[0x48:]))
	}
	data := []Piece{{Offset: driveHeaderSize, Size: next - driveHeaderSize}}

	sameName := func(name string) string { return name }
	entries, err := a.merge(changes, sameName, func(e *Entry, f File) error {
		content, err := f.bytes()
		if err != nil {
			return err
		}
		var packed bytes.Buffer
		w, err := zlib.NewWriterLevel(&packed, zlib.BestCompression)
		if err != nil {
			return err
		}
		if _, err := w.Write(content); err != nil {
			return err
		}
		if err := w.Close(); err != nil {
			return err
		}
		e.record = make([]byte, driveFileSize)
		if a != nil && a.Has(e.Name) {
			old := a.entries[a.byName[strings.ToLower(e.Name)]]
			e.Name = old.Name
			copy(e.record, old.record) // for the time
		}
		e.offset, e.size = next, int64(packed.Len())
		binary.LittleEndian.PutUint32(e.record[0x40:], driveCompressed)
		binary.LittleEndian.PutUint32(e.record[0x4C:], uint32(e.size))
		binary.LittleEndian.PutUint32(e.record[0x50:], uint32(len(content)))
		binary.LittleEndian.PutUint32(e.record[0x54:], uint32(e.offset))
		data = append(data, dataPiece(packed.Bytes()))
		next += e.size
		return nil
	})
	if err != nil {
		return nil, err
	}

	index, err := l.index(entries, uint32(next))
	if err != nil {
		return nil, err
	}
	binary.LittleEndian.PutUint32(head[0x44:], uint32(next)+uint32(len(index)))
	binary.LittleEndian.PutUint32(head[0x48:], uint32(next))
	im.add(dataPiece(head))
	im.add(data...)
	im.add(dataPiece(index))
	return []Part{{Image: im}}, nil
}

// A driveNode is a folder, or a file with its entry.
type driveNode struct {
	name     string
	entry    *Entry
	children []*driveNode
	position uint32
}

// index returns the index for an offset. Folders are where their first file is.
func (l driveLayout) index(entries []Entry, start uint32) ([]byte, error) {
	root := &driveNode{}
	for i := range entries {
		folder, rest := root, entries[i].Name
		for {
			name, below, more := strings.Cut(rest, "/")
			if !more {
				folder.children = append(folder.children, &driveNode{name: name, entry: &entries[i]})
				break
			}
			folder, rest = folder.folder(name), below
		}
	}

	var index []byte
	var last uint32 // offset of the record in front
	var write func(parent *driveNode) error
	write = func(parent *driveNode) error {
		var before *driveNode
		for i, n := range parent.children {
			n.position = start + uint32(len(index))
			kind, length := uint32(driveFolder), uint32(0x20+l.folderSize)
			if n.entry != nil {
				kind, length = driveFile, 0x20+driveFileSize
			}
			raw, err := encodeName(n.name)
			if err != nil {
				return err
			}
			if limit := min(int(length)-0x20, driveNameSize); len(raw) >= limit {
				return fmt.Errorf("%s: the name is too long", n.name)
			}

			record := make([]byte, length)
			links, body := record[0x10:0x20], record[0x20:]
			binary.LittleEndian.PutUint32(record, kind)
			binary.LittleEndian.PutUint32(record[4:], length)
			binary.LittleEndian.PutUint32(record[8:], last)
			if before != nil {
				binary.LittleEndian.PutUint32(links, before.position)
			}
			binary.LittleEndian.PutUint32(links[8:], parent.position)
			if n.entry != nil {
				copy(body, n.entry.record)
			} else {
				binary.LittleEndian.PutUint32(links[12:], n.position+length)
			}
			copy(body, raw)
			encryptRecord(body)

			at := len(index)
			index = append(index, record...)
			last, before = n.position, n
			if err := write(n); err != nil {
				return err
			}
			// The positions behind the children are only known now.
			if i+1 < len(parent.children) {
				binary.LittleEndian.PutUint32(index[at+0x14:], start+uint32(len(index)))
			}
			encryptRecord(index[at+0x10 : at+0x20])
		}
		return nil
	}
	if err := write(root); err != nil {
		return nil, err
	}

	// Every record but the last one names the one behind it.
	for at := 0; at < len(index); {
		length := int(binary.LittleEndian.Uint32(index[at+4:]))
		if at+length < len(index) {
			binary.LittleEndian.PutUint32(index[at+12:], start+uint32(at+length))
		}
		at += length
	}
	return index, nil
}

// folder returns the folder with a name, which it adds if there is none. Upper and lower case are the same.
func (n *driveNode) folder(name string) *driveNode {
	for _, c := range n.children {
		if c.entry == nil && strings.EqualFold(c.name, name) {
			return c
		}
	}
	c := &driveNode{name: name}
	n.children = append(n.children, c)
	return c
}

// decryptRecord decrypts a part of a record of the index in place. All bytes but the first change their places.
func decryptRecord(data []byte) {
	data[0] = ^data[0]
	data = data[1:]
	xorRight(data)
	for i := 0; i+1 < len(data); i += 2 {
		data[i], data[i+1] = data[i+1]^0xAA, data[i]^0x55
	}
	xorLeft(data)
	for i, j := 0, len(data)-1; i < len(data)/2; i, j = i+1, j-1 {
		data[i], data[j] = data[j]^0x0F, data[i]^0xF0
	}
}

// encryptRecord is the reverse of [decryptRecord].
func encryptRecord(data []byte) {
	data[0] = ^data[0]
	data = data[1:]
	for i, j := 0, len(data)-1; i < len(data)/2; i, j = i+1, j-1 {
		data[i], data[j] = data[j]^0xF0, data[i]^0x0F
	}
	xorLeft(data)
	for i := 0; i+1 < len(data); i += 2 {
		data[i], data[i+1] = data[i+1]^0x55, data[i]^0xAA
	}
	xorRight(data)
}

// xorLeft applies a running key that rotates by 17 or 11 bits, depending on the bits of the length.
func xorLeft(data []byte) {
	xorRotating(data, uint32(len(data)), func(odd bool) int {
		if odd {
			return 17
		}
		return 11
	})
}

// xorRight applies a running key that rotates back by 7 or 5 bits, depending on the inverted bits of the length.
func xorRight(data []byte) {
	xorRotating(data, ^uint32(len(data)), func(odd bool) int {
		if odd {
			return -7
		}
		return -5
	})
}

func xorRotating(data []byte, seed uint32, rotation func(odd bool) int) {
	var key uint32
	left := seed
	for i := range data {
		data[i] ^= byte(key)
		// The games also handle a key that becomes 0 here, which needs far longer data than a record.
		key = bits.RotateLeft32(key, rotation(left&1 != 0)) + 1
		if left >>= 1; left == 0 {
			left = seed
		}
	}
}
