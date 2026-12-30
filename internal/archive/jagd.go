package archive

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
)

const (
	jagdRecordSize = 44
	jagdNameSize   = 32
	jagdMaxFiles   = 128        // the game reads the index into a buffer of this size
	jagdPlain      = 0xFFFFFFFF // the stored size of a file that is not compressed
)

// jagdLayout has the data in front, then one record per file and the number of files in the last 4 bytes. A record is
// the name, the offset, the stored size and the size of the content. The files of the game are zlib streams.
type jagdLayout struct{}

// jagdIndex returns the records and their offset, or an error if this is another format.
func jagdIndex(f *os.File, size int64) ([]byte, int64, error) {
	bad := errors.New("no index at the end of the archive")
	var tail [4]byte
	if _, err := f.ReadAt(tail[:], max(size-4, 0)); err != nil {
		return nil, 0, bad
	}
	count := int64(binary.LittleEndian.Uint32(tail[:]))
	start := size - 4 - count*jagdRecordSize
	if count == 0 || count > jagdMaxFiles || start < 0 {
		return nil, 0, bad
	}
	index := make([]byte, count*jagdRecordSize)
	if _, err := f.ReadAt(index, start); err != nil {
		return nil, 0, err
	}
	for record := range slices.Chunk(index, jagdRecordSize) {
		offset, stored := jagdPosition(record)
		if bytes.IndexByte(record[:jagdNameSize], 0) < 1 || offset+stored > start {
			return nil, 0, bad
		}
	}
	return index, start, nil
}

func jagdPosition(record []byte) (offset, stored int64) {
	offset = int64(binary.LittleEndian.Uint32(record[32:]))
	stored = int64(binary.LittleEndian.Uint32(record[36:]))
	if stored == jagdPlain {
		stored = int64(binary.LittleEndian.Uint32(record[40:]))
	}
	return offset, stored
}

func (jagdLayout) read(f *os.File, size int64) ([]Entry, error) {
	index, _, err := jagdIndex(f, size)
	if err != nil {
		return nil, err
	}
	var entries []Entry
	for record := range slices.Chunk(index, jagdRecordSize) {
		raw, _, _ := bytes.Cut(record[:jagdNameSize], []byte{0})
		offset, stored := jagdPosition(record)
		entries = append(entries, Entry{
			Name:   strings.ReplaceAll(decodeName(raw), `\`, "/"),
			raw:    raw,
			record: record,
			offset: offset,
			size:   stored,
		})
	}
	return entries, nil
}

func (jagdLayout) decode(e *Entry, stored []byte) ([]byte, error) {
	if binary.LittleEndian.Uint32(e.record[36:]) == jagdPlain {
		return stored, nil
	}
	r, err := zlib.NewReader(bytes.NewReader(stored))
	if err != nil {
		return nil, err
	}
	size := int64(binary.LittleEndian.Uint32(e.record[40:]))
	content, err := io.ReadAll(io.LimitReader(r, size+1))
	if err == nil && int64(len(content)) != size {
		err = errors.New("the content has the wrong size")
	}
	return content, err
}

func (jagdLayout) build(a *Archive, changes []change) ([]Part, error) {
	im := &Image{}
	var next int64
	if a != nil {
		_, start, err := jagdIndex(a.file, a.size)
		if err != nil {
			return nil, err
		}
		im.base = a.file
		im.add(Piece{Size: start})
		next = start
	}

	toRaw := func(name string) string { return strings.ReplaceAll(name, "/", `\`) }
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		if len(e.raw) >= jagdNameSize {
			return errors.New("the name is too long")
		}
		piece, err := f.piece()
		if err != nil {
			return err
		}
		im.add(piece)
		e.record = make([]byte, jagdRecordSize)
		copy(e.record, e.raw)
		binary.LittleEndian.PutUint32(e.record[32:], uint32(next))
		binary.LittleEndian.PutUint32(e.record[36:], jagdPlain)
		binary.LittleEndian.PutUint32(e.record[40:], uint32(piece.Size))
		next += piece.Size
		return nil
	})
	if err != nil {
		return nil, err
	}
	if len(entries) > jagdMaxFiles {
		return nil, fmt.Errorf("the archive would have %d files, the game reads at most %d", len(entries), jagdMaxFiles)
	}

	var index []byte
	for _, e := range entries {
		index = append(index, e.record...)
	}
	im.add(dataPiece(binary.LittleEndian.AppendUint32(index, uint32(len(entries)))))
	return []Part{{Image: im}}, nil
}
