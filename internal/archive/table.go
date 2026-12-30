package archive

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"path"
	"slices"
	"strings"
)

const tableMark = 0x100

// tableLayout has a header with the number of files, then one entry per file, which has its name, its offset and its
// size.
type tableLayout struct {
	header     string // the start of the header of a new archive
	headerSize int64
	countAt    int // position of the number of files in the header
	nameSize   int
	entrySize  int64
	encrypted  bool // files with the extension .txt are encrypted
	lowerCase  bool // the game looks for names in lower case
}

var (
	kartTable = tableLayout{
		header:     "Moorhuhn Kart 2" + strings.Repeat("\x00", 0x15) + "\x00\x01",
		headerSize: 0x40, countAt: 0x20, nameSize: 0x68, entrySize: 0x80, encrypted: true,
	}
	wantedTable = tableLayout{
		header:     "\x02",
		headerSize: 8, countAt: 4, nameSize: 0x80, entrySize: 0x90, lowerCase: true,
	}
)

func isKartTable(head []byte) bool {
	return int64(len(head)) >= kartTable.headerSize && binary.LittleEndian.Uint32(head[0x24:]) == tableMark
}

// isWantedTable accepts the only version that is known, with the name of the first file behind the header.
func isWantedTable(head []byte) bool {
	return binary.LittleEndian.Uint32(head) == 2 && head[wantedTable.headerSize] != 0
}

func (l tableLayout) read(f *os.File, size int64) ([]Entry, error) {
	head := make([]byte, l.headerSize)
	if _, err := f.ReadAt(head, 0); err != nil {
		return nil, err
	}
	count := int64(binary.LittleEndian.Uint32(head[l.countAt:]))
	if l.start(int(count)) > size {
		return nil, errors.New("the index is larger than the archive")
	}
	table := make([]byte, count*l.entrySize)
	if _, err := f.ReadAt(table, l.headerSize); err != nil {
		return nil, err
	}
	entries := make([]Entry, 0, count)
	for record := range slices.Chunk(table, int(l.entrySize)) {
		entries = append(entries, readRecord(record, l.nameSize))
	}
	return entries, nil
}

// readRecord returns the entry for a record with a name, an offset and a size.
func readRecord(record []byte, nameSize int) Entry {
	raw, _, _ := bytes.Cut(record[:nameSize], []byte{0})
	return Entry{
		Name:   strings.ReplaceAll(decodeName(raw), `\`, "/"),
		raw:    raw,
		record: record,
		offset: int64(binary.LittleEndian.Uint32(record[nameSize:])),
		size:   int64(binary.LittleEndian.Uint32(record[nameSize+4:])),
	}
}

// writeRecord is the reverse of [readRecord] for a file at another offset.
func writeRecord(record []byte, nameSize int, e Entry, offset int64) error {
	if len(e.raw) >= nameSize {
		return fmt.Errorf("%s: the name is too long", e.Name)
	}
	if e.record != nil {
		copy(record, e.record)
	} else {
		copy(record, e.raw)
	}
	binary.LittleEndian.PutUint32(record[nameSize:], uint32(offset))
	binary.LittleEndian.PutUint32(record[nameSize+4:], uint32(e.size))
	return nil
}

func (l tableLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	if l.encrypted && isEncrypted(e.Name) {
		decrypt(stored)
	}
	return stored, nil
}

func (l tableLayout) build(a *Archive, changes []change) ([]Part, error) {
	head := make([]byte, l.headerSize)
	copy(head, l.header)

	im := &Image{}
	var baseStart, baseEnd int64 // the data of the original archive, without its index
	if a != nil {
		if _, err := a.file.ReadAt(head, 0); err != nil {
			return nil, err
		}
		im.base = a.file
		baseStart, baseEnd = l.start(len(a.entries)), a.size
	}

	next := baseEnd
	var added []Piece
	toRaw := func(name string) string {
		if l.lowerCase {
			name = strings.ToLower(name)
		}
		return backslashes(name)
	}
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		piece, err := f.piece()
		if err != nil {
			return err
		}
		if l.encrypted && isEncrypted(e.Name) {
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
	start := l.start(len(entries))
	binary.LittleEndian.PutUint32(head[l.countAt:], uint32(len(entries)))
	index := make([]byte, start)
	copy(index, head)
	for i, e := range entries {
		record := index[l.headerSize+int64(i)*l.entrySize:][:l.entrySize]
		if err := writeRecord(record, l.nameSize, e, e.offset-baseStart+start); err != nil {
			return nil, err
		}
	}
	im.add(dataPiece(index), Piece{Offset: baseStart, Size: baseEnd - baseStart})
	im.add(added...)
	return []Part{{Image: im}}, nil
}

// start returns the offset of the data behind an index with n entries.
func (l tableLayout) start(n int) int64 { return l.headerSize + int64(n)*l.entrySize }

func backslashes(name string) string { return strings.ReplaceAll(name, "/", `\`) }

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
