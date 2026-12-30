package archive

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"strings"
)

const (
	wtnMagic      = "MUDGE4.0"
	wtnHeaderSize = 0x40
	wtnKey        = 0x88
	wtnOffsetKey  = 0xFFAA5533
	wtnSizeKey    = 0x3355AAFF

	wtnFolder = 1
	wtnFile   = 2
	wtnObject = 3 // read like a file

	wtnMaxDepth = 64 // of folders, so that a damaged archive cannot fill the stack
)

// wtnLayout has a header with the offsets of the list of free ranges at 38h and of the index at 3Ch, which both are
// behind the data. The index is a tree. Each node has a byte for its type, a number, its name, for files a list of
// ranges, and its children. All bytes of a file are XORed with 88h.
type wtnLayout struct{}

// wtnReader reads the index. The first error sticks.
type wtnReader struct {
	data    []byte
	entries []Entry
	err     error
}

func (r *wtnReader) bytes(n uint32) []byte {
	if r.err != nil || int64(n) > int64(len(r.data)) {
		r.err = errors.Join(r.err, errors.New("the index is damaged"))
		return nil
	}
	b := r.data[:n]
	r.data = r.data[n:]
	return b
}

func (r *wtnReader) number() uint32 {
	if b := r.bytes(4); b != nil {
		return binary.LittleEndian.Uint32(b)
	}
	return 0
}

// node reads a node and its children. The path is the one of its parent.
func (r *wtnReader) node(path []byte, depth int) {
	record := r.bytes(5) // type and number
	name := r.bytes(r.number())
	if r.err != nil {
		return
	}
	if len(path) > 0 {
		name = bytes.Join([][]byte{path, name}, []byte{'/'})
	}
	switch kind := record[0]; kind {
	case wtnFolder:
		if depth > wtnMaxDepth {
			r.err = errors.New("the index has too many nested folders")
		}
		for n := r.number(); n > 0 && r.err == nil; n-- {
			r.node(name, depth+1)
		}
	case wtnFile, wtnObject:
		ranges := r.number()
		offset, size := r.number()^wtnOffsetKey, r.number()^wtnSizeKey
		children := r.number()
		if r.err == nil && (ranges != 1 || children != 0) {
			r.err = fmt.Errorf("%s is split, which is not supported", decodeName(name))
		}
		r.entries = append(r.entries, Entry{
			Name: decodeName(name), raw: name, record: record, offset: int64(offset), size: int64(size),
		})
	default:
		r.err = fmt.Errorf("the index has an unknown type %d", kind)
	}
}

func (wtnLayout) read(f *os.File, size int64) ([]Entry, error) {
	head := make([]byte, wtnHeaderSize)
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	start := int64(binary.LittleEndian.Uint32(head[0x3C:]))
	if start > size {
		return nil, errors.New("the index lies outside of the archive")
	}
	r := &wtnReader{data: make([]byte, size-start)}
	if _, err := f.ReadAt(r.data, start); err != nil {
		return nil, err
	}
	r.node(nil, 0)
	return r.entries, r.err
}

func (wtnLayout) decode(_ *Entry, stored []byte) ([]byte, error) {
	wtnCrypt(stored)
	return stored, nil
}

func wtnCrypt(data []byte) {
	for i := range data {
		data[i] ^= wtnKey
	}
}

func (wtnLayout) build(a *Archive, changes []change) ([]Part, error) {
	head := make([]byte, wtnHeaderSize)
	copy(head, wtnMagic)
	free := make([]byte, 4) // a list with nothing in it
	im := &Image{}
	next := int64(wtnHeaderSize)
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		start := int64(binary.LittleEndian.Uint32(head[0x38:]))
		end := int64(binary.LittleEndian.Uint32(head[0x3C:]))
		if start < wtnHeaderSize || end < start || end > a.size {
			return nil, errors.New("the header is damaged")
		}
		free = make([]byte, end-start)
		if _, err := a.file.ReadAt(free, start); err != nil {
			return nil, err
		}
		im.base = a.file
		next = start
	}

	im.add(dataPiece(head), Piece{Offset: wtnHeaderSize, Size: next - wtnHeaderSize}) // head is completed below
	toRaw := func(name string) string { return name }
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		content, err := f.bytes()
		if err != nil {
			return err
		}
		content = bytes.Clone(content)
		wtnCrypt(content)
		im.add(dataPiece(content))
		e.record = []byte{wtnFile, 0, 0, 0, 0}
		e.offset, e.size = next, int64(len(content))
		next += e.size
		return nil
	})
	if err != nil {
		return nil, err
	}

	root := &wtnNode{}
	for i := range entries {
		if err := root.insert(&entries[i], entries[i].raw); err != nil {
			return nil, err
		}
	}
	binary.LittleEndian.PutUint32(head[0x38:], uint32(next))
	binary.LittleEndian.PutUint32(head[0x3C:], uint32(next+int64(len(free))))
	im.add(dataPiece(root.append(free)))
	return []Part{{Image: im}}, nil
}

// A wtnNode is a folder, or a file when it has an entry.
type wtnNode struct {
	name     []byte
	entry    *Entry
	children []*wtnNode
}

// insert adds a file below a folder. The game compares names without case.
func (n *wtnNode) insert(e *Entry, path []byte) error {
	name, rest, nested := bytes.Cut(path, []byte{'/'})
	if !nested {
		n.children = append(n.children, &wtnNode{name: name, entry: e})
		return nil
	}
	for _, child := range n.children {
		if strings.EqualFold(decodeName(child.name), decodeName(name)) {
			if child.entry != nil {
				return fmt.Errorf("%s: %s is a file, not a folder", e.Name, child.entry.Name)
			}
			return child.insert(e, rest)
		}
	}
	child := &wtnNode{name: name}
	n.children = append(n.children, child)
	return child.insert(e, rest)
}

func (n *wtnNode) append(index []byte) []byte {
	if n.entry != nil {
		index = append(index, n.entry.record...)
	} else {
		index = append(index, wtnFolder, 0, 0, 0, 0)
	}
	index = binary.LittleEndian.AppendUint32(index, uint32(len(n.name)))
	index = append(index, n.name...)
	if n.entry != nil {
		index = binary.LittleEndian.AppendUint32(index, 1)
		index = binary.LittleEndian.AppendUint32(index, uint32(n.entry.offset)^wtnOffsetKey)
		index = binary.LittleEndian.AppendUint32(index, uint32(n.entry.size)^wtnSizeKey)
	}
	index = binary.LittleEndian.AppendUint32(index, uint32(len(n.children)))
	for _, child := range n.children {
		index = child.append(index)
	}
	return index
}
