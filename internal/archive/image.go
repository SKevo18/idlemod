package archive

import (
	"errors"
	"fmt"
	"io"
	"maps"
	"os"
	"slices"
	"strings"
)

// A Piece is a run of bytes of an image. It comes from Data, from the file at Path, or, when both are empty, from the
// original archive.
type Piece struct {
	Data   []byte
	Path   string
	Offset int64 // in the original archive or in the file at Path
	Size   int64
}

// FromBase reports whether the piece is a range of the original archive.
func (p Piece) FromBase() bool { return p.Data == nil && p.Path == "" }

func dataPiece(data []byte) Piece {
	if data == nil {
		data = []byte{}
	}
	return Piece{Data: data, Size: int64(len(data))}
}

// An Image is the content of an archive as a list of pieces.
type Image struct {
	Pieces []Piece

	base io.ReaderAt
}

func (im *Image) add(pieces ...Piece) {
	for _, p := range pieces {
		if p.Size > 0 {
			im.Pieces = append(im.Pieces, p)
		}
	}
}

// Size returns the size of the archive in bytes.
func (im *Image) Size() int64 {
	var size int64
	for _, p := range im.Pieces {
		size += p.Size
	}
	return size
}

// WriteTo writes the complete archive.
func (im *Image) WriteTo(w io.Writer) (int64, error) {
	var written int64
	for _, p := range im.Pieces {
		n, err := im.writePiece(w, p)
		written += n
		if err != nil {
			return written, err
		}
	}
	return written, nil
}

func (im *Image) writePiece(w io.Writer, p Piece) (int64, error) {
	if p.Data != nil {
		n, err := w.Write(p.Data)
		return int64(n), err
	}
	source := im.base
	if p.Path != "" {
		f, err := os.Open(p.Path)
		if err != nil {
			return 0, err
		}
		defer f.Close()
		source = f
	}
	n, err := io.Copy(w, io.NewSectionReader(source, p.Offset, p.Size))
	if err == nil && n != p.Size {
		err = fmt.Errorf("%s: %w", p.Path, io.ErrUnexpectedEOF)
	}
	return n, err
}

// WriteFile writes the complete archive to a file. A failed write leaves no file behind.
func (im *Image) WriteFile(path string) (err error) {
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	defer func() {
		if err = errors.Join(err, f.Close()); err != nil {
			err = errors.Join(err, os.Remove(path))
		}
	}()
	_, err = im.WriteTo(f)
	return err
}

// Replace returns the archive with the given files replaced or added. The names are paths with forward slashes.
func (a *Archive) Replace(files map[string]File) (*Image, error) {
	im, err := layouts[a.Format].build(a, sortedChanges(files))
	if err != nil {
		return nil, err
	}
	return checked(im)
}

// Create returns a new archive with the given files.
func Create(format Format, files map[string]File) (*Image, error) {
	l, ok := layouts[format]
	if !ok {
		return nil, fmt.Errorf("unknown archive format %q", format)
	}
	im, err := l.build(nil, sortedChanges(files))
	if err != nil {
		return nil, err
	}
	return checked(im)
}

func checked(im *Image) (*Image, error) {
	if size := im.Size(); size > maxSize {
		return nil, fmt.Errorf("the archive would have %d bytes, more than its format allows", size)
	}
	return im, nil
}

// sortedChanges makes the result independent of the order of the map.
func sortedChanges(files map[string]File) []change {
	changes := make([]change, 0, len(files))
	for _, name := range slices.Sorted(maps.Keys(files)) {
		changes = append(changes, change{name, files[name]})
	}
	return changes
}

// merge returns the index with the changes. For every change it calls store, which adds the content to the image and
// sets the position in the entry. A replaced file keeps its stored name, a new one gets the name from rawName.
func (a *Archive) merge(changes []change, rawName func(string) string, store func(*Entry, File) error) ([]Entry, error) {
	var entries []Entry
	if a != nil {
		entries = slices.Clone(a.entries)
	}
	for _, c := range changes {
		same := func(e Entry) bool { return strings.EqualFold(e.Name, c.name) }
		stored := Entry{Name: c.name}
		first := slices.IndexFunc(entries, same)
		if first >= 0 {
			stored.raw = entries[first].raw
		} else {
			raw, err := encodeName(rawName(c.name))
			if err != nil {
				return nil, err
			}
			stored.raw = raw
		}
		if err := store(&stored, c.file); err != nil {
			return nil, fmt.Errorf("%s: %w", c.name, err)
		}
		if first < 0 {
			entries = append(entries, stored)
			continue
		}
		for i, e := range entries {
			if same(e) {
				entries[i] = stored
			}
		}
	}
	return entries, nil
}
