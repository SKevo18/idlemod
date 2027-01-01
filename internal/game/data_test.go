package game

import (
	"errors"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

func contentFiles(contents map[string]string) map[string]archive.File {
	files := map[string]archive.File{}
	for name, content := range contents {
		files[name] = archive.File{Data: []byte(content)}
	}
	return files
}

func openGame(t *testing.T, g Game, location string) *Data {
	t.Helper()
	d, err := g.Open(location)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { d.Close() })
	return d
}

func wantFiles(t *testing.T, d *Data, want map[string]string) {
	t.Helper()
	names := d.Names()
	slices.Sort(names)
	if sorted := slices.Sorted(maps.Keys(want)); !slices.Equal(names, sorted) {
		t.Errorf("files %q; want %q", names, sorted)
	}
	for name, content := range want {
		if got, err := d.ReadFile(name); err != nil || string(got) != content {
			t.Errorf("%s = %q, %v; want %q", name, got, err, content)
		}
	}
}

func TestSeveralArchives(t *testing.T) {
	g, err := ByID("tiger_and_chicken")
	if err != nil {
		t.Fatal(err)
	}
	contents := map[string]string{
		"pkg/shared.zip/textures/a.dds": "a",
		"pkg/mine.zip/textures/a.dds":   "another a",
		"audio/speech.fsb":              "speech",
	}
	dir := t.TempDir()
	parts, err := g.Create(contentFiles(contents))
	if err != nil {
		t.Fatal(err)
	}
	if err := g.Write(parts, dir); err != nil {
		t.Fatal(err)
	}
	// Files outside of the folders with data do not count.
	if err := os.WriteFile(filepath.Join(dir, "other.zip"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	d := openGame(t, g, dir)
	wantFiles(t, d, contents)
	if _, err := d.ReadFile("audio/missing.fsb"); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("a missing file: %v; want ErrNotExist", err)
	}

	changed := map[string]string{
		"PKG/mine.zip/textures/A.dds": "changed",
		"pkg/mine.zip/new.bin":        "new",
		"audio/Speech.fsb":            "other speech",
	}
	if parts, err = d.Replace(contentFiles(changed)); err != nil {
		t.Fatal(err)
	}
	var paths []string
	for _, p := range parts {
		paths = append(paths, p.Path())
	}
	if want := []string{"audio/speech.fsb", "pkg/mine.zip"}; !slices.Equal(paths, want) {
		t.Errorf("changed %q; want %q", paths, want)
	}
	modded := t.TempDir()
	if err := g.Write(parts, modded); err != nil {
		t.Fatal(err)
	}
	wantFiles(t, openGame(t, g, modded), map[string]string{
		"pkg/mine.zip/textures/a.dds": "changed",
		"pkg/mine.zip/new.bin":        "new",
		"audio/speech.fsb":            "other speech",
	})

	for _, name := range []string{"audio/new.fsb", "pkg/new.zip/a.bin", "readme.txt"} {
		if _, err := d.Replace(contentFiles(map[string]string{name: "x"})); err == nil {
			t.Errorf("the new file %s is accepted, but the game would not see it", name)
		}
	}
	if parts, err := d.Replace(nil); err != nil || len(parts) != 0 {
		t.Errorf("%d parts change without files, %v", len(parts), err)
	}

	unpacked := t.TempDir()
	if err := d.Unpack(unpacked); err != nil {
		t.Fatal(err)
	}
	for name, content := range contents {
		if got, err := os.ReadFile(filepath.Join(unpacked, filepath.FromSlash(name))); err != nil || string(got) != content {
			t.Errorf("unpacked %s = %q, %v; want %q", name, got, err, content)
		}
	}
}
