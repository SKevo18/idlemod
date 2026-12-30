package archive

import (
	"bufio"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"

	"golang.org/x/text/encoding/charmap"
)

// sarLayout has an index with one record per file, which is the length of the name, the name, a byte of flags, the
// offset and the size twice. With the index in front, the offsets count from the end of the index. With the index
// behind the data, they count from the start of the file.
type sarLayout struct{ indexBehind bool }

func (l sarLayout) headerSize() int64 {
	if l.indexBehind {
		return 16 // magic, version, number of files, offset of the index
	}
	return 12 // magic, version, number of files
}

func (l sarLayout) read(f *os.File, size int64) ([]Entry, error) {
	head := make([]byte, l.headerSize())
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	start := l.headerSize()
	if l.indexBehind {
		start = int64(binary.LittleEndian.Uint32(head[12:]))
	}
	index := bufio.NewReader(io.NewSectionReader(f, start, size-start))

	var entries []Entry
	position := start
	for range binary.LittleEndian.Uint32(head[8:]) {
		length, err := index.ReadByte()
		if err != nil {
			return nil, fmt.Errorf("read the index: %w", err)
		}
		record := make([]byte, int(length)+13)
		if _, err := io.ReadFull(index, record); err != nil {
			return nil, fmt.Errorf("read the index: %w", err)
		}
		raw, rest := record[:length], record[length:]
		name := strings.ReplaceAll(strings.ReplaceAll(decodeName(raw), ":", ""), `\`, "/")
		if rest[0] != 0 {
			return nil, fmt.Errorf("%s is compressed, which is not supported", name)
		}
		entries = append(entries, Entry{
			Name:   name,
			raw:    raw,
			offset: int64(binary.LittleEndian.Uint32(rest[1:])),
			size:   int64(binary.LittleEndian.Uint32(rest[5:])),
		})
		position += int64(length) + 14
	}
	if !l.indexBehind {
		for i := range entries {
			entries[i].offset += position
		}
	}
	return entries, nil
}

func (sarLayout) decode(_ *Entry, stored []byte) ([]byte, error) { return stored, nil }

func (l sarLayout) build(a *Archive, changes []change) ([]Part, error) {
	head := make([]byte, l.headerSize())
	if l.indexBehind {
		copy(head, "SARCFV\x01\x01")
	} else {
		copy(head, "SARC\x02")
	}

	im := &Image{}
	baseStart, baseEnd := l.headerSize(), l.headerSize() // the data of the original archive, without its index
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		im.base = a.file
		if l.indexBehind {
			baseEnd = int64(binary.LittleEndian.Uint32(head[12:]))
		} else {
			for _, e := range a.entries {
				baseStart += int64(len(e.raw)) + 14
			}
			baseEnd = a.size
		}
	}

	next := baseEnd
	var added []Piece
	entries, err := a.merge(changes, sarName, func(e *Entry, f File) error {
		piece, err := f.piece()
		if err != nil {
			return err
		}
		added = append(added, piece)
		e.offset, e.size = next, piece.Size
		next += piece.Size
		return nil
	})
	if err != nil {
		return nil, err
	}

	var index []byte
	for _, e := range entries {
		if len(e.raw) > 255 {
			return nil, fmt.Errorf("%s: the name is too long", e.Name)
		}
		offset := e.offset
		if !l.indexBehind {
			offset -= baseStart
		}
		index = append(index, byte(len(e.raw)))
		index = append(index, e.raw...)
		index = append(index, 0)
		index = binary.LittleEndian.AppendUint32(index, uint32(offset))
		index = binary.LittleEndian.AppendUint32(index, uint32(e.size))
		index = binary.LittleEndian.AppendUint32(index, uint32(e.size))
	}

	binary.LittleEndian.PutUint32(head[8:], uint32(len(entries)))
	data := Piece{Offset: baseStart, Size: baseEnd - baseStart}
	if l.indexBehind {
		binary.LittleEndian.PutUint32(head[12:], uint32(next))
		im.add(dataPiece(head), data)
		im.add(added...)
		im.add(dataPiece(index))
	} else {
		im.add(dataPiece(append(head, index...)), data)
		im.add(added...)
	}
	return []Part{{Image: im}}, nil
}

// sarName turns D/folder/file into D:\folder\file.
func sarName(name string) string {
	name = strings.ReplaceAll(name, "/", `\`)
	if len(name) > 1 && name[1] == '\\' {
		return name[:1] + ":" + name[1:]
	}
	return name
}

// The games store names in Windows-1252.
func decodeName(raw []byte) string {
	name := make([]rune, len(raw))
	for i, b := range raw {
		name[i] = charmap.Windows1252.DecodeByte(b)
	}
	return string(name)
}

func encodeName(name string) ([]byte, error) {
	raw := make([]byte, 0, len(name))
	for _, r := range name {
		b, ok := charmap.Windows1252.EncodeRune(r)
		if !ok {
			return nil, errors.New(name + ": the name has characters that the games do not know")
		}
		raw = append(raw, b)
	}
	return raw, nil
}
