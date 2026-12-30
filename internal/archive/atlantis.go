package archive

import (
	"bytes"
	"encoding/binary"
	"errors"
	"os"
	"slices"
	"strings"
)

const (
	atlantisRecordSize = 264
	atlantisNameSize   = 256
)

// atlantisLayout has an index file with one record per file, which is the offset, the name and the size. A record
// without a name is the end of the index. The data file has the plain files. The game only looks for names that start
// with /garel_version/.
type atlantisLayout struct{}

func (atlantisLayout) dataExt() string { return ".dat" }

// The index has no magic, but every name in it is an absolute path.
func isAtlantis(head []byte, size int64) bool {
	return size%atlantisRecordSize == 0 && head[4] == '/'
}

func (atlantisLayout) read(f *os.File, size int64) ([]Entry, error) {
	index := make([]byte, size)
	if _, err := f.ReadAt(index, 0); err != nil {
		return nil, err
	}
	var entries []Entry
	for record := range slices.Chunk(index, atlantisRecordSize) {
		if len(record) < atlantisRecordSize {
			break
		}
		raw, _, ok := bytes.Cut(record[4:][:atlantisNameSize], []byte{0})
		if !ok {
			return nil, errors.New("the index has a name without an end")
		}
		if len(raw) == 0 {
			return entries, nil
		}
		name := strings.ReplaceAll(decodeName(raw), `\`, "/")
		entries = append(entries, Entry{
			Name:   strings.TrimPrefix(name, "/"),
			raw:    raw,
			offset: int64(binary.LittleEndian.Uint32(record)),
			size:   int64(binary.LittleEndian.Uint32(record[atlantisRecordSize-4:])),
		})
	}
	return nil, errors.New("the index has no end")
}

func (atlantisLayout) decode(_ *Entry, stored []byte) ([]byte, error) { return stored, nil }

func (l atlantisLayout) build(a *Archive, changes []change) ([]Part, error) {
	data := &Image{}
	var next int64
	if a != nil {
		data.base = a.data
		data.add(Piece{Size: a.size})
		next = a.size
	}
	toRaw := func(name string) string { return "/" + name }
	entries, err := a.merge(changes, toRaw, func(e *Entry, f File) error {
		if len(e.raw) >= atlantisNameSize {
			return errors.New("the name is too long")
		}
		piece, err := f.piece()
		if err != nil {
			return err
		}
		data.add(piece)
		e.offset, e.size = next, piece.Size
		next += piece.Size
		return nil
	})
	if err != nil {
		return nil, err
	}

	index := make([]byte, (len(entries)+1)*atlantisRecordSize)
	for i, e := range entries {
		record := index[i*atlantisRecordSize:][:atlantisRecordSize]
		binary.LittleEndian.PutUint32(record, uint32(e.offset))
		copy(record[4:], e.raw)
		binary.LittleEndian.PutUint32(record[atlantisRecordSize-4:], uint32(e.size))
	}
	return []Part{{Image: &Image{Pieces: []Piece{dataPiece(index)}}, Ext: ".idx"}, {Image: data, Ext: l.dataExt()}}, nil
}
