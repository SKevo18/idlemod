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
	// PlainZip is an ordinary ZIP file, used by Tiger and Chicken and TINcan Escape.
	PlainZip Format = "plain-zip"
	// Block3, BlockWinter, BlockX, BlockRemake, BlockPiraten and BlockInvasion have an index of records in front of
	// data in blocks of 512 bytes. They are named after their Moorhuhn games, which differ in the size of the index.
	Block3        Format = "block-3"
	BlockWinter   Format = "block-winter"
	BlockX        Format = "block-x"
	BlockRemake   Format = "block-remake"
	BlockPiraten  Format = "block-piraten"
	BlockInvasion Format = "block-invasion"
	// Wanted has a table of 144-byte entries in front of the data, used by Moorhuhn Wanted.
	Wanted Format = "wanted"
	// DrivePharao and DriveFluch have zlib streams and an encrypted tree of files behind them, used by Schatz des
	// Pharao and Fluch des Goldes.
	DrivePharao Format = "drive-pharao"
	DriveFluch  Format = "drive-fluch"
	// SarFront is the SAR format with its index in front of the data, used by Moorhuhn Kart 3 and TINcan Race.
	SarFront Format = "sar-front"
	// SarBack is the SAR format with its index behind the data, used by Moorhuhn Kart Thunder and Director's Cut.
	SarBack Format = "sar-back"
	// Jagd has zlib streams with the index at the end, used by Moorhuhnjagd.
	Jagd Format = "jagd"
	// Wtn is the format of the mudGE engine, used by Moorhuhn 2.
	Wtn Format = "wtn"
	// Atlantis has its index in a file next to the data, used by Moorhuhn Atlantis.
	Atlantis Format = "atlantis"
	// Shark3D has a compressed stream in encoded blocks, used by Moorhuhn - Das verbotene Schloss.
	Shark3D Format = "shark3d"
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
	read(f *os.File, size int64) ([]Entry, error)
	// decode turns the stored bytes of a file into its content.
	decode(e *Entry, stored []byte) ([]byte, error)
	// build returns the parts with the given index changes. A nil archive builds from nothing.
	build(a *Archive, changes []change) ([]Part, error)
}

// A splitLayout has its index and its data in two files. Entries have offsets in the data file.
type splitLayout interface {
	layout
	dataExt() string // of the data file, which has the name of the index file
}

var layouts = map[Format]layout{
	Zip:           zipLayout{keyed: true},
	PlainZip:      zipLayout{},
	Table:         kartTable,
	Wanted:        wantedTable,
	Block3:        blockLayout{magic: "MH3 ", edition: "V1.0 ", nameSize: 0x30, indexSize: 16000},
	BlockWinter:   blockLayout{magic: "MH-W ", edition: "V1.0", nameSize: 0x30, indexSize: 9600},
	BlockX:        blockLayout{magic: "MHX ", edition: "XXL V1.0", nameSize: 0x30, indexSize: 32000},
	BlockRemake:   blockLayout{magic: "MH 1 REMAKE", nameSize: 0x30, indexSize: 32000},
	BlockPiraten:  blockLayout{magic: "MHP ", edition: "XXL", nameSize: 0x40, indexSize: 40000},
	BlockInvasion: blockLayout{magic: "MHINV ", edition: "XXL V1.0", nameSize: 0x40, indexSize: 40000},
	DrivePharao:   driveLayout{title: "MH-Pharao", folderSize: 0x50},
	DriveFluch:    driveLayout{title: "MHA2", folderSize: 0x20},
	SarFront:      sarLayout{},
	SarBack:       sarLayout{indexBehind: true},
	Jagd:          jagdLayout{},
	Wtn:           wtnLayout{},
	Atlantis:      atlantisLayout{},
	Shark3D:       sharkLayout{},
}

// An Archive is an open archive file.
type Archive struct {
	Format Format

	file    *os.File // has the index
	data    *os.File // has the files, usually the same as file
	size    int64    // of data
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
	a := &Archive{file: f, data: f, size: info.Size()}
	if a.Format, err = detect(f, a.size); err != nil {
		return nil, err
	}
	if a.entries, err = layouts[a.Format].read(f, a.size); err != nil {
		return nil, err
	}
	if split, ok := layouts[a.Format].(splitLayout); ok {
		if a.data, err = os.Open(withExt(f.Name(), split.dataExt())); err != nil {
			return nil, err
		}
		if info, err = a.data.Stat(); err != nil {
			return nil, errors.Join(err, a.data.Close())
		}
		a.size = info.Size()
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

func detect(f *os.File, size int64) (Format, error) {
	head := make([]byte, 0x40)
	if n, err := f.ReadAt(head, 0); err != nil && (err != io.EOF || n < 16) {
		return "", err
	}
	switch {
	case string(head[:6]) == "SARCFV":
		return SarBack, nil
	case string(head[:4]) == "SARC":
		return SarFront, nil
	case isKartTable(head):
		return Table, nil
	case string(head[:4]) == localMagic:
		return PlainZip, nil
	case isWantedTable(head):
		return Wanted, nil
	case string(head[:8]) == wtnMagic:
		return Wtn, nil
	case string(head[:len(sharkMagic)]) == sharkMagic:
		return Shark3D, nil
	}
	for format, l := range layouts {
		if l, ok := l.(interface{ matches(head []byte) bool }); ok && l.matches(head) {
			return format, nil
		}
	}
	if _, _, err := jagdIndex(f, size); err == nil {
		return Jagd, nil
	}
	if isAtlantis(head, size) {
		return Atlantis, nil
	}
	applyKey(head[:4], 0)
	if string(head[:4]) == localMagic {
		return Zip, nil
	}
	return "", errors.New("unknown archive format")
}

// Close closes the archive file. Images made from the archive cannot be written after that.
func (a *Archive) Close() error {
	err := a.file.Close()
	if a.data != a.file {
		err = errors.Join(err, a.data.Close())
	}
	return err
}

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
	if _, err := a.data.ReadAt(stored, e.offset); err != nil {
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
