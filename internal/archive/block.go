package archive

import (
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"strings"
)

// blockSize is what every file and the index are padded to. The games do not need it, but the originals have it.
const blockSize = 512

// blockEnd is the name of the last record, which has no size.
const blockEnd = "****"

// blockLayout has an index of records with a name, an offset, a size and 8 empty bytes. The first record is the
// header, which has a title, the start of the data and the number 1. A checksum of the data is at the end of the
// archive. No game looks at it.
type blockLayout struct {
	magic     string // the start of the title, which every edition of a game has
	edition   string // the rest of the title in a new archive
	nameSize  int
	indexSize int // the bytes that the game reads as its index
}

func (l blockLayout) matches(head []byte) bool { return strings.HasPrefix(string(head), l.magic) }

func (l blockLayout) recordSize() int { return l.nameSize + 16 }

func (l blockLayout) read(f *os.File, size int64) ([]Entry, error) {
	recordSize := l.recordSize()
	head := make([]byte, recordSize)
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	start := int64(binary.LittleEndian.Uint32(head[l.nameSize:]))
	if start < int64(2*recordSize) || start > size-checksumSize || (size-start)%blockSize != checksumSize {
		return nil, errors.New("damaged header")
	}
	index := make([]byte, start)
	if _, err := f.ReadAt(index, 0); err != nil {
		return nil, err
	}
	var entries []Entry
	for index = index[recordSize:]; len(index) >= recordSize; index = index[recordSize:] {
		e := readRecord(index[:recordSize], l.nameSize)
		if e.size == 0 {
			return entries, nil
		}
		entries = append(entries, e)
	}
	return nil, errors.New("the index has no end")
}

func (blockLayout) decode(_ *Entry, stored []byte) ([]byte, error) { return stored, nil }

func (l blockLayout) build(a *Archive, changes []change) ([]Part, error) {
	recordSize := l.recordSize()
	head := make([]byte, recordSize)
	copy(head, l.magic+l.edition)
	binary.LittleEndian.PutUint32(head[l.nameSize+4:], 1)

	im := &Image{}
	var baseStart, baseEnd int64 // the data of the original archive, without its index and its checksum
	checksum := make([]byte, checksumSize)
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		im.base = a.file
		baseStart, baseEnd = int64(binary.LittleEndian.Uint32(head[l.nameSize:])), a.size-checksumSize
		if _, err := a.file.ReadAt(checksum, baseEnd); err != nil {
			return nil, err
		}
	}

	next := baseEnd
	sum := binary.LittleEndian.Uint32(checksum)
	var added []Piece
	entries, err := a.merge(changes, backslashes, func(e *Entry, f File) error {
		content, err := f.bytes()
		if err != nil {
			return err
		}
		if len(content) == 0 {
			return errors.New("the game cannot have empty files, because they end its index")
		}
		padded := make([]byte, alignBlock(len(content)))
		copy(padded, content)
		for i := 0; i < len(padded); i += 4 {
			sum += binary.LittleEndian.Uint32(padded[i:])
		}
		added = append(added, dataPiece(padded))
		e.offset, e.size = next, int64(len(content))
		next += int64(len(padded))
		return nil
	})
	if err != nil {
		return nil, err
	}

	used := (len(entries) + 2) * recordSize // with the header and the end
	if used > l.indexSize {
		return nil, fmt.Errorf("the game reads only %d files", l.indexSize/recordSize-2)
	}
	// The data moves when the index grows.
	start := alignBlock(used)
	index := make([]byte, start)
	copy(index, head)
	binary.LittleEndian.PutUint32(index[l.nameSize:], uint32(start))
	for i, e := range entries {
		record := index[(i+1)*recordSize:][:recordSize]
		if err := writeRecord(record, l.nameSize, e, e.offset-baseStart+int64(start)); err != nil {
			return nil, err
		}
	}
	end := index[used-recordSize:]
	copy(end, blockEnd)
	binary.LittleEndian.PutUint32(end[l.nameSize:], uint32(start))

	im.add(dataPiece(index), Piece{Offset: baseStart, Size: baseEnd - baseStart})
	im.add(added...)
	im.add(dataPiece(binary.LittleEndian.AppendUint32(nil, sum)))
	return []Part{{Image: im}}, nil
}

func alignBlock(n int) int { return (n + blockSize - 1) / blockSize * blockSize }
