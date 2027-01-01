package game

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

// Data is the open data of a game. It names a file by its path in the archive. In a game with more than one archive,
// it is the path in the game folder, where an archive is like a folder: pkg/shared.zip/textures/axes.dds.
type Data struct {
	game     Game
	archives []openArchive
	loose    []looseFile
}

type openArchive struct {
	*archive.Archive
	path   string // in the game folder
	prefix string // of the names of its files
}

type looseFile struct {
	name string
	file string // the path on this computer
}

// Open opens the data of the game.
func (i Install) Open() (*Data, error) {
	if i.Paths == nil {
		return i.Game.Open(i.DataPath())
	}
	return i.Game.Open(i.Dir)
}

// Open opens the archive of the game, or the game folder if the game has more than one archive.
func (g Game) Open(location string) (*Data, error) {
	d := &Data{game: g}
	if g.Paths == nil {
		return d, d.addArchive(location, g.Data, "")
	}
	for _, p := range g.Paths {
		err := filepath.WalkDir(filepath.Join(location, filepath.FromSlash(p)), func(file string, e fs.DirEntry, err error) error {
			if err != nil || e.IsDir() || e.Name() == ".DS_Store" {
				return err
			}
			relative, err := filepath.Rel(location, file)
			if err != nil {
				return err
			}
			name := filepath.ToSlash(relative)
			if g.isArchive(name) {
				return d.addArchive(file, name, name+"/")
			}
			d.loose = append(d.loose, looseFile{name, file})
			return nil
		})
		if err != nil {
			return nil, errors.Join(err, d.Close())
		}
	}
	return d, nil
}

func (d *Data) addArchive(file, name, prefix string) error {
	a, err := archive.Open(file)
	if err != nil {
		return err
	}
	if a.Format != d.game.Format {
		return errors.Join(fmt.Errorf("%s is not an archive of %s", file, d.game.Name), a.Close())
	}
	d.archives = append(d.archives, openArchive{a, name, prefix})
	return nil
}

// isArchive reports whether a path belongs to an archive in a game with more than one.
func (g Game) isArchive(name string) bool { return strings.EqualFold(path.Ext(name), path.Ext(g.Data)) }

// Close closes all archives.
func (d *Data) Close() error {
	var err error
	for _, a := range d.archives {
		err = errors.Join(err, a.Close())
	}
	return err
}

// Names returns the names of all files.
func (d *Data) Names() []string {
	var names []string
	for _, a := range d.archives {
		for _, name := range a.Names() {
			names = append(names, a.prefix+name)
		}
	}
	for _, l := range d.loose {
		names = append(names, l.name)
	}
	return names
}

// ReadFile returns the content of a file. Upper and lower case are the same, as in the games.
func (d *Data) ReadFile(name string) ([]byte, error) {
	if i, inside := d.find(name); i >= 0 {
		return d.archives[i].ReadFile(inside)
	}
	i := d.findLoose(name)
	if i < 0 {
		return nil, fmt.Errorf("%s: %w", name, fs.ErrNotExist)
	}
	return os.ReadFile(d.loose[i].file)
}

// find returns the archive for a name, or -1, and the name in there.
func (d *Data) find(name string) (int, string) {
	for i, a := range d.archives {
		if n := len(a.prefix); len(name) >= n && strings.EqualFold(name[:n], a.prefix) {
			return i, name[n:]
		}
	}
	return -1, ""
}

func (d *Data) findLoose(name string) int {
	return slices.IndexFunc(d.loose, func(l looseFile) bool { return strings.EqualFold(l.name, name) })
}

// Unpack writes all files below a folder.
func (d *Data) Unpack(dir string) error {
	for _, a := range d.archives {
		if err := a.Unpack(filepath.Join(dir, filepath.FromSlash(a.prefix))); err != nil {
			return fmt.Errorf("%s: %w", a.path, err)
		}
	}
	for _, l := range d.loose {
		im, err := archive.ImageOf(archive.File{Path: l.file})
		if err != nil {
			return err
		}
		if err := writeFile(im, filepath.Join(dir, filepath.FromSlash(l.name))); err != nil {
			return err
		}
	}
	return nil
}

// A Part is a new version of a file in the game folder, which is an archive, a part of one, or a loose file.
type Part struct {
	archive.Part
	of string // the path of the archive or loose file
}

// Path returns the path in the game folder, with forward slashes.
func (p Part) Path() string { return p.Part.Path(p.of) }

func partsOf(parts []archive.Part, of string) []Part {
	all := make([]Part, len(parts))
	for i, p := range parts {
		all[i] = Part{p, of}
	}
	return all
}

// Replace returns the parts of the data that change with the given files. New files can only get into archives.
func (d *Data) Replace(files map[string]archive.File) ([]Part, error) {
	var parts []Part
	inside := make([]map[string]archive.File, len(d.archives))
	for name, file := range files {
		if i, rest := d.find(name); i >= 0 {
			if inside[i] == nil {
				inside[i] = map[string]archive.File{}
			}
			inside[i][rest] = file
			continue
		}
		i := d.findLoose(name)
		if i < 0 {
			return nil, fmt.Errorf("%s: %s has no such file, and new files work only in its archives", name, d.game.Name)
		}
		im, err := archive.ImageOf(file)
		if err != nil {
			return nil, err
		}
		parts = append(parts, Part{archive.Part{Image: im}, d.loose[i].name})
	}
	for i, a := range d.archives {
		if inside[i] == nil && d.game.Paths != nil {
			continue
		}
		replaced, err := a.Replace(inside[i])
		if err != nil {
			return nil, err
		}
		parts = append(parts, partsOf(replaced, a.path)...)
	}
	slices.SortFunc(parts, func(a, b Part) int { return strings.Compare(a.Path(), b.Path()) })
	return parts, nil
}

// Create returns new data with the given files.
func (g Game) Create(files map[string]archive.File) ([]Part, error) {
	if g.Paths == nil {
		parts, err := archive.Create(g.Format, files)
		return partsOf(parts, g.Data), err
	}
	var parts []Part
	inside := map[string]map[string]archive.File{} // by the path of the archive
	for name, file := range files {
		if archivePath, rest := g.split(name); archivePath != "" {
			if inside[archivePath] == nil {
				inside[archivePath] = map[string]archive.File{}
			}
			inside[archivePath][rest] = file
			continue
		}
		im, err := archive.ImageOf(file)
		if err != nil {
			return nil, err
		}
		parts = append(parts, Part{archive.Part{Image: im}, name})
	}
	for archivePath, files := range inside {
		created, err := archive.Create(g.Format, files)
		if err != nil {
			return nil, err
		}
		parts = append(parts, partsOf(created, archivePath)...)
	}
	return parts, nil
}

// split cuts a name behind the folder that stands for an archive. The path is empty for a loose file.
func (g Game) split(name string) (archivePath, rest string) {
	for i, r := range name {
		if r == '/' && g.isArchive(name[:i]) {
			return name[:i], name[i+1:]
		}
	}
	return "", ""
}

// Write writes the parts to an archive, or into a folder if the game has more than one archive.
func (g Game) Write(parts []Part, location string) error {
	for _, p := range parts {
		target := p.Part.Path(location)
		if g.Paths != nil {
			target = filepath.Join(location, filepath.FromSlash(p.Path()))
		}
		if err := writeFile(p.Image, target); err != nil {
			return err
		}
	}
	return nil
}

func writeFile(im *archive.Image, target string) error {
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return err
	}
	return im.WriteFile(target)
}
