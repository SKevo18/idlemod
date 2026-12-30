package archive

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"path"
	"slices"
	"strings"
)

const (
	tableHeaderSize = 0x40
	tableEntrySize  = 0x80
	tableNameSize   = 0x68
	tableMark       = 0x100
	tableMagic      = "Moorhuhn Kart 2"
)

// tableLayout has a header with the number of files at 20h and the number 100h at 24h, then one entry per file with
// its name, its offset at 68h and its size at 6Ch. Files with the extension .txt are encrypted.
type tableLayout struct{}

func isTable(head []byte) bool {
	return len(head) >= tableHeaderSize && binary.LittleEndian.Uint32(head[0x24:]) == tableMark
}

func (tableLayout) read(r io.ReaderAt, size int64) ([]Entry, error) {
	head := make([]byte, tableHeaderSize)
	if _, err := r.ReadAt(head, 0); err != nil {
		return nil, err
	}
	count := int64(binary.LittleEndian.Uint32(head[0x20:]))
	if tableStart(int(count)) > size {
		return nil, errors.New("the index is larger than the archive")
	}
	table := make([]byte, count*tableEntrySize)
	if _, err := r.ReadAt(table, tableHeaderSize); err != nil {
		return nil, err
	}
	entries := make([]Entry, 0, count)
	for record := range slices.Chunk(table, tableEntrySize) {
		raw, _, _ := bytes.Cut(record[:tableNameSize], []byte{0})
		entries = append(entries, Entry{
			Name:   strings.ReplaceAll(decodeName(raw), `\`, "/"),
			raw:    raw,
			record: record,
			offset: int64(binary.LittleEndian.Uint32(record[0x68:])),
			size:   int64(binary.LittleEndian.Uint32(record[0x6C:])),
		})
	}
	return entries, nil
}

func (tableLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	if isEncrypted(e.Name) {
		decrypt(stored)
	}
	return stored, nil
}

func (tableLayout) build(a *Archive, changes []change) (*Image, error) {
	head := make([]byte, tableHeaderSize)
	copy(head, tableMagic)
	binary.LittleEndian.PutUint32(head[0x24:], tableMark)

	im := &Image{}
	var baseStart, baseEnd int64 // the data of the original archive, without its index
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		im.base = a.file
		baseStart, baseEnd = tableStart(len(a.entries)), a.size
	}

	next := baseEnd
	var added []Piece
	toRaw := func(name string) string { return strings.ReplaceAll(name, "/", `\`) }
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		piece, err := f.piece()
		if err != nil {
			return err
		}
		if isEncrypted(e.Name) {
			content, err := f.bytes()
			if err != nil {
				return err
			}
			content = bytes.Clone(content)
			encrypt(content)
			piece = dataPiece(content)
		}
		added = append(added, piece)
		e.offset, e.size = next, piece.Size
		next += piece.Size
		return nil
	})
	if err != nil {
		return nil, err
	}

	// The data moves when the index grows.
	start := tableStart(len(entries))
	binary.LittleEndian.PutUint32(head[0x20:], uint32(len(entries)))
	index := make([]byte, start)
	copy(index, head)
	for i, e := range entries {
		if len(e.raw) >= tableNameSize {
			return nil, fmt.Errorf("%s: the name is too long", e.Name)
		}
		record := index[tableHeaderSize+i*tableEntrySize:][:tableEntrySize]
		if e.record != nil {
			copy(record, e.record)
		} else {
			copy(record, e.raw)
		}
		binary.LittleEndian.PutUint32(record[0x68:], uint32(e.offset-baseStart+start))
		binary.LittleEndian.PutUint32(record[0x6C:], uint32(e.size))
	}
	im.add(dataPiece(index), Piece{Offset: baseStart, Size: baseEnd - baseStart})
	im.add(added...)
	return im, nil
}

// tableStart returns the offset of the data behind an index with n entries.
func tableStart(n int) int64 { return tableHeaderSize + int64(n)*tableEntrySize }

func isEncrypted(name string) bool { return strings.EqualFold(path.Ext(name), ".txt") }

// The cipher swaps the neighbouring bits of every byte and XORs it with a running key.
func encrypt(data []byte) {
	key := uint16(0x1234)
	for i, b := range data {
		data[i] = swapBits(b) ^ byte(key)
		key = key*3 + 2
	}
}

func decrypt(data []byte) {
	key := uint16(0x1234)
	for i, b := range data {
		data[i] = swapBits(b ^ byte(key))
		key = key*3 + 2
	}
}

func swapBits(b byte) byte { return b>>1&0x55 | b<<1&0xAA }
