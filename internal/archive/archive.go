// Package archive reads the data archives of the supported games and describes modified ones.
//
// A modified archive is an [Image], a list of pieces that are mostly unchanged ranges of the original file. It can be
// written out as a complete archive or served to the game piece by piece without copying the original.
package archive

import (
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
)

// A Format is the layout of an archive.
type Format string

const (
	// Zip is a ZIP file under an XOR key, used by Moorhuhn Kart and Moorhuhn Kart Extra.
	Zip Format = "zip"
	// Table has a table of 128-byte entries in front of the data, used by Moorhuhn Kart 2 and Schatzjäger 1 to 3.
	Table Format = "table"
	// SarFront is the SAR format with its index in front of the data, used by Moorhuhn Kart 3 and TINcan Race.
	SarFront Format = "sar-front"
	// SarBack is the SAR format with its index behind the data, used by Moorhuhn Kart Thunder and Director's Cut.
	SarBack Format = "sar-back"
)

// ErrNotFound is returned for a file that is not in the archive.
var ErrNotFound = errors.New("not in the archive")

// maxSize is the largest archive whose offsets fit the 32-bit fields of every format.
const maxSize = 1<<32 - 1

// An Entry is a file in an archive.
type Entry struct {
	// Name is the path with forward slashes and without the colon of a drive letter.
	Name string

	raw    []byte // the name as stored
	record []byte // the stored index record, for formats that keep more than name, offset and size
	offset int64  // from the start of the file
	size   int64  // stored bytes
}

// A layout is one format's way to read and build archives.
type layout interface {
	// read returns the index.
	read(r io.ReaderAt, size int64) ([]Entry, error)
	// decode turns the stored bytes of a file into its content.
	decode(e *Entry, stored []byte) ([]byte, error)
	// build returns the image with the given index changes. A nil archive builds from nothing.
	build(a *Archive, changes []change) (*Image, error)
}

var layouts = map[Format]layout{
	Zip:      zipLayout{},
	Table:    tableLayout{},
	SarFront: sarLayout{},
	SarBack:  sarLayout{indexBehind: true},
}

// An Archive is an open archive file.
type Archive struct {
	Format Format

	file    *os.File
	size    int64
	entries []Entry
	byName  map[string]int // lower-case name to the index of the entry that the games use
}

// Open opens an archive and reads its index. The format is taken from the content.
func Open(path string) (*Archive, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	a, err := open(f)
	if err != nil {
		return nil, errors.Join(fmt.Errorf("%s: %w", path, err), f.Close())
	}
	return a, nil
}

func open(f *os.File) (*Archive, error) {
	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	a := &Archive{file: f, size: info.Size()}
	if a.Format, err = detect(f); err != nil {
		return nil, err
	}
	if a.entries, err = layouts[a.Format].read(f, a.size); err != nil {
		return nil, err
	}
	a.byName = make(map[string]int, len(a.entries))
	for i, e := range a.entries {
		if e.offset < 0 || e.size < 0 || e.offset+e.size > a.size {
			return nil, fmt.Errorf("%s lies outside of the archive", e.Name)
		}
		// Some archives list a file twice. The games use the last one.
		a.byName[strings.ToLower(e.Name)] = i
	}
	return a, nil
}

func detect(r io.ReaderAt) (Format, error) {
	head := make([]byte, tableHeaderSize)
	if n, err := r.ReadAt(head, 0); err != nil && (err != io.EOF || n < 16) {
		return "", err
	}
	switch {
	case string(head[:6]) == "SARCFV":
		return SarBack, nil
	case string(head[:4]) == "SARC":
		return SarFront, nil
	case isTable(head):
		return Table, nil
	}
	applyKey(head[:4], 0)
	if string(head[:4]) == localMagic {
		return Zip, nil
	}
	return "", errors.New("unknown archive format")
}

// Close closes the archive file. Images made from the archive cannot be written after that.
func (a *Archive) Close() error { return a.file.Close() }

// Names returns the names of all files in the order of the archive, without the ones that a later file replaces.
func (a *Archive) Names() []string {
	names := make([]string, 0, len(a.byName))
	for i, e := range a.entries {
		if a.byName[strings.ToLower(e.Name)] == i {
			names = append(names, e.Name)
		}
	}
	return names
}

// Has reports whether the archive has a file. Upper and lower case are the same, as in the games.
func (a *Archive) Has(name string) bool {
	_, ok := a.byName[strings.ToLower(name)]
	return ok
}

// ReadFile returns the content of a file.
func (a *Archive) ReadFile(name string) ([]byte, error) {
	i, ok := a.byName[strings.ToLower(name)]
	if !ok {
		return nil, fmt.Errorf("%s: %w", name, ErrNotFound)
	}
	e := &a.entries[i]
	stored := make([]byte, e.size)
	if _, err := a.file.ReadAt(stored, e.offset); err != nil {
		return nil, fmt.Errorf("%s: %w", name, err)
	}
	content, err := layouts[a.Format].decode(e, stored)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", name, err)
	}
	return content, nil
}

// A File is the new content of a file, either in memory or on disk.
type File struct {
	Data []byte
	Path string // read when Data is nil
}

func (f File) bytes() ([]byte, error) {
	if f.Data != nil || f.Path == "" {
		return f.Data, nil
	}
	return os.ReadFile(f.Path)
}

// piece returns the file as a piece of an image, without reading it.
func (f File) piece() (Piece, error) {
	if f.Data != nil || f.Path == "" {
		return dataPiece(f.Data), nil
	}
	info, err := os.Stat(f.Path)
	if err != nil {
		return Piece{}, err
	}
	return Piece{Path: f.Path, Size: info.Size()}, nil
}

// A change is a new file for the index, or new content for the entries with that name.
type change struct {
	name string
	file File
}
