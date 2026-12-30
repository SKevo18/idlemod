package archive

import (
	"bytes"
	"errors"
	"maps"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var formats = []Format{
	Zip, Table, SarFront, SarBack, PlainZip, Wanted, DrivePharao, DriveFluch,
	Block3, BlockWinter, BlockX, BlockRemake, BlockPiraten, BlockInvasion,
	Jagd, Wtn, Atlantis, Shark3D,
}

// plain are files whose names every format can store.
var plain = map[string]string{
	"one.bin":     "first file",
	"Two.TXT":     "a text file, which one format encrypts",
	"empty.bin":   "",
	"grün.bin":    "a name outside of ASCII",
	"padding.bin": strings.Repeat("0123456789", 100),
}

// plainFor leaves out what a format cannot store, and adds enough for an archive with blocks that stay the same.
func plainFor(format Format) map[string]string {
	contents := maps.Clone(plain)
	if _, ok := layouts[format].(blockLayout); ok {
		delete(contents, "empty.bin")
	}
	if format == Shark3D {
		contents["noise.bin"] = noise(20000)
	}
	return contents
}

func files(contents map[string]string) map[string]File {
	m := map[string]File{}
	for name, content := range contents {
		m[name] = File{Data: []byte(content)}
	}
	return m
}

func write(t *testing.T, parts []Part) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "archive.dat")
	if err := WriteParts(parts, path); err != nil {
		t.Fatal(err)
	}
	return parts[0].Path(path)
}

func openArchive(t *testing.T, path string) *Archive {
	t.Helper()
	a, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { a.Close() })
	return a
}

func create(t *testing.T, format Format, contents map[string]string) *Archive {
	t.Helper()
	parts, err := Create(format, files(contents))
	if err != nil {
		t.Fatal(err)
	}
	return openArchive(t, write(t, parts))
}

func wantContents(t *testing.T, a *Archive, want map[string]string) {
	t.Helper()
	if got := a.Names(); len(got) != len(want) {
		t.Errorf("Names() = %q; want %d names", got, len(want))
	}
	for name, content := range want {
		if got, err := a.ReadFile(name); err != nil || string(got) != content {
			t.Errorf("ReadFile(%q) = %.40q, %v; want %.40q", name, got, err, content)
		}
	}
}

func TestCreate(t *testing.T) {
	for _, format := range formats {
		t.Run(string(format), func(t *testing.T) {
			contents := plainFor(format)
			a := create(t, format, contents)
			if a.Format != format {
				t.Errorf("Open found format %q; want %q", a.Format, format)
			}
			wantContents(t, a, contents)
			if _, err := a.ReadFile("missing"); !errors.Is(err, ErrNotFound) {
				t.Errorf("ReadFile of a missing file: %v; want ErrNotFound", err)
			}
		})
	}
}

func TestReplace(t *testing.T) {
	for _, format := range formats {
		t.Run(string(format), func(t *testing.T) {
			contents := plainFor(format)
			a := create(t, format, contents)
			parts, err := a.Replace(files(map[string]string{
				"ONE.bin": "a replacement that is longer than the first file",
				"two.txt": "x",
				"new.txt": "added",
			}))
			if err != nil {
				t.Fatal(err)
			}
			var fromBase int64
			for _, part := range parts {
				for _, p := range part.Pieces {
					if p.FromBase() {
						fromBase += p.Size
					}
				}
			}
			if fromBase == 0 {
				t.Error("the image uses nothing of the original archive")
			}
			contents["one.bin"] = "a replacement that is longer than the first file"
			contents["Two.TXT"] = "x"
			contents["new.txt"] = "added"
			wantContents(t, openArchive(t, write(t, parts)), contents)
		})
	}
}

func TestReplaceNothingKeepsTheArchive(t *testing.T) {
	for _, format := range formats {
		t.Run(string(format), func(t *testing.T) {
			original := write(t, must(Create(format, files(plainFor(format)))))
			parts, err := openArchive(t, original).Replace(nil)
			if err != nil {
				t.Fatal(err)
			}
			want, _ := os.ReadFile(original)
			if got, _ := os.ReadFile(write(t, parts)); !bytes.Equal(got, want) {
				t.Error("the archive changed")
			}
		})
	}
}

// Thunder lists some files twice and uses the last one.
func TestReplaceDuplicate(t *testing.T) {
	a := create(t, SarBack, map[string]string{"D/a.bin": "old", "D/b.bin": "other"})
	a.entries[0].raw = a.entries[1].raw
	a.entries[0].Name = a.entries[1].Name
	parts, err := a.Replace(files(map[string]string{"d/B.bin": "new"}))
	if err != nil {
		t.Fatal(err)
	}
	b := openArchive(t, write(t, parts))
	wantContents(t, b, map[string]string{"D/b.bin": "new"})
	if len(b.entries) != 2 || b.entries[0].offset != b.entries[1].offset {
		t.Errorf("entries = %+v; want two for the same data", b.entries)
	}
}

func TestStoredNames(t *testing.T) {
	tests := []struct {
		format     Format
		name, want string
	}{
		{Table, "data/mk2/a.txt", `data\mk2\a.txt`},
		{SarFront, "D/Moorhuhnkart/a.bmp", `D:\Moorhuhnkart\a.bmp`},
		{SarBack, "config.xml", "config.xml"},
		{PlainZip, "textures/A.dds", "textures/A.dds"},
		{Wanted, "Data/xxl/A.txt", `data\xxl\a.txt`},
		{BlockX, "data/gfx/A.bmp", `data\gfx\A.bmp`},
	}
	for _, tt := range tests {
		a := create(t, tt.format, map[string]string{tt.name: "x"})
		if got := string(a.entries[0].raw); got != tt.want {
			t.Errorf("%s stores %q as %q; want %q", tt.format, tt.name, got, tt.want)
		}
		wantContents(t, a, map[string]string{tt.name: "x"})
	}
}

func TestCreateRejectsNames(t *testing.T) {
	for _, tt := range []struct {
		format Format
		name   string
	}{
		{Table, strings.Repeat("n", kartTable.nameSize)},
		{Block3, strings.Repeat("n", 0x30)},
		{DrivePharao, strings.Repeat("n", 0x40)},
		{DriveFluch, strings.Repeat("n", 0x20) + "/a"},
		{SarBack, strings.Repeat("n", 256)},
		{SarFront, "日本.txt"},
	} {
		if _, err := Create(tt.format, files(map[string]string{tt.name: ""})); err == nil {
			t.Errorf("Create(%s) accepts the name %q", tt.format, tt.name)
		}
	}
}

// The samples come from the first version of this tool, whose archives the games load.
func TestOpenSamples(t *testing.T) {
	want, err := FilesIn("testdata/files")
	if err != nil {
		t.Fatal(err)
	}
	for _, sample := range []string{"sample_mhk_1", "sample_mhk_2", "sample_mhk_3", "sample_mhk_4"} {
		t.Run(sample, func(t *testing.T) {
			dir := t.TempDir()
			if err := openArchive(t, filepath.Join("testdata/packed", sample)).Unpack(dir); err != nil {
				t.Fatal(err)
			}
			got, err := FilesIn(dir)
			if err != nil {
				t.Fatal(err)
			}
			if len(got) != len(want) {
				t.Errorf("unpacked %d files; want %d", len(got), len(want))
			}
			for name := range want {
				if !bytes.Equal(must(got[name].bytes()), must(want[name].bytes())) {
					t.Errorf("%s has the wrong content", name)
				}
			}
		})
	}
}

func TestUnpackStaysInFolder(t *testing.T) {
	a := create(t, Table, map[string]string{"../outside.bin": "x"})
	dir := filepath.Join(t.TempDir(), "inside")
	if err := a.Unpack(dir); err == nil {
		t.Error("Unpack wrote a file outside of its folder")
	}
}

func TestOpenDamaged(t *testing.T) {
	for _, format := range formats {
		whole := must(os.ReadFile(write(t, must(Create(format, files(plainFor(format)))))))
		for _, size := range []int{0, 3, 20, 100, len(whole) - 1} {
			path := filepath.Join(t.TempDir(), "damaged")
			if err := os.WriteFile(path, whole[:size], 0o644); err != nil {
				t.Fatal(err)
			}
			if a, err := Open(path); err == nil {
				a.Close()
				t.Errorf("Open(%s, first %d of %d bytes) succeeds", format, size, len(whole))
			}
		}
	}
}

func TestDino(t *testing.T) {
	for _, tt := range []struct {
		name     string
		convert  func(from, to string) error
		from, to string
	}{
		{"unpack", UnpackDino, "testdata/dino_packed", "testdata/dino"},
		{"pack", PackDino, "testdata/dino", "testdata/dino_packed"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			dir := t.TempDir()
			if err := tt.convert(tt.from, dir); err != nil {
				t.Fatal(err)
			}
			got, want := must(FilesIn(dir)), must(FilesIn(tt.to))
			if len(got) != len(want) {
				t.Errorf("%d files; want %d", len(got), len(want))
			}
			for name := range want {
				if !bytes.Equal(must(got[name].bytes()), must(want[name].bytes())) {
					t.Errorf("%s has the wrong content", name)
				}
			}
		})
	}
}

func must[T any](v T, err error) T {
	if err != nil {
		panic(err)
	}
	return v
}
