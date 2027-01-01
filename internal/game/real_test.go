package game

import (
	"bytes"
	"encoding/json"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"strings"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

// signatures are the first bytes of common types of files.
var signatures = map[string]string{
	".bmp": "BM", ".dds": "DDS ", ".fsb": "FSB", ".jpg": "\xFF\xD8\xFF", ".ogg": "OggS", ".png": "\x89PNG", ".wav": "RIFF",
}

// The folder build/test/games has copies of real games, which are not in the repository.
func TestRealGames(t *testing.T) {
	if testing.Short() {
		t.Skip("this reads several gigabytes")
	}
	const root = "../../build/test"
	list, err := os.ReadFile(root + "/games.json")
	if err != nil {
		t.Skip("there are no games to test with")
	}
	var exes map[string]string
	if err := json.Unmarshal(list, &exes); err != nil {
		t.Fatal(err)
	}
	for _, g := range All {
		exe, ok := exes[g.ID]
		if !ok {
			continue
		}
		t.Run(g.ID, func(t *testing.T) {
			t.Parallel()
			dir := filepath.Join(root, "games", filepath.Dir(filepath.FromSlash(exe)))
			entries, err := os.ReadDir(dir)
			if err != nil {
				t.Skip(err)
			}
			install, ok := at(dir, entries)
			if !ok || install.ID != g.ID {
				t.Fatalf("found %q in %s", install.ID, dir)
			}
			d, err := install.Open()
			if err != nil {
				t.Fatal(err)
			}
			defer d.Close()
			readAll(t, d)
			for _, a := range d.archives {
				keepsBytes(t, dir, a)
				replaceOne(t, a)
			}
		})
	}
}

func readAll(t *testing.T, d *Data) {
	names := d.Names()
	wrong, checked := 0, 0
	for _, name := range names {
		if !fs.ValidPath(name) {
			t.Errorf("%q cannot be unpacked", name)
		}
		content, err := d.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		if signature := signatures[strings.ToLower(path.Ext(name))]; signature != "" {
			checked++
			if !bytes.HasPrefix(content, []byte(signature)) {
				wrong++
				t.Logf("%s starts with %q", name, content[:min(len(content), 8)])
			}
		}
	}
	t.Logf("%d files in %d archives, %d of %d have the wrong signature", len(names), len(d.archives), wrong, checked)
	// Some games have a few files with the wrong extension.
	if len(names) == 0 || wrong*50 > checked {
		t.Error("the content is wrong")
	}
}

// keepsBytes checks that an archive without changes is the original, without reading what comes from there anyway.
func keepsBytes(t *testing.T, dir string, a openArchive) {
	parts, err := a.Replace(nil)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range parts {
		name := filepath.Join(dir, filepath.FromSlash(p.Path(a.path)))
		original, err := os.Open(name)
		if err != nil {
			t.Fatal(err)
		}
		defer original.Close()
		var position int64
		for _, piece := range p.Pieces {
			if piece.FromBase() {
				if piece.Offset != position {
					t.Errorf("%s moves its data from %d to %d", name, piece.Offset, position)
				}
			} else {
				want := make([]byte, piece.Size)
				if _, err := original.ReadAt(want, position); err != nil || !bytes.Equal(piece.Data, want) {
					t.Errorf("%s changes at %d (%v)", name, position, err)
				}
			}
			position += piece.Size
		}
		if info, err := original.Stat(); err != nil || info.Size() != position {
			t.Errorf("%s has %d bytes after a change of nothing", name, position)
		}
	}
}

// replaceOne changes a file in the middle, and reads it, the first and the last file from the result.
func replaceOne(t *testing.T, a openArchive) {
	names := a.Names()
	changed := names[len(names)/2]
	content := bytes.Repeat([]byte("changed "), 1000)
	parts, err := a.Replace(map[string]archive.File{changed: {Data: content}})
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	file := filepath.Join(dir, "archive"+path.Ext(a.path))
	if err := archive.WriteParts(parts, file); err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir) // there can be many large ones
	b, err := archive.Open(file)
	if err != nil {
		t.Fatal(err)
	}
	defer b.Close()
	if b.Format != a.Format || len(b.Names()) != len(names) {
		t.Errorf("%s has %d files in the format %s after a change", a.path, len(b.Names()), b.Format)
	}
	for _, name := range []string{names[0], changed, names[len(names)-1]} {
		want := content
		if name != changed {
			if want, err = a.ReadFile(name); err != nil {
				t.Fatal(err)
			}
		}
		if got, err := b.ReadFile(name); err != nil || !bytes.Equal(got, want) {
			t.Errorf("%s in %s is wrong after a change of %s (%v)", name, a.path, changed, err)
		}
	}
}
