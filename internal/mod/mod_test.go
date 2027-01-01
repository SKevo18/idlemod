package mod

import (
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/SKevo18/restomod/internal/archive"
)

type fakeGame map[string]string

func (g fakeGame) ReadFile(name string) ([]byte, error) {
	for n, content := range g {
		if strings.EqualFold(n, name) {
			return []byte(content), nil
		}
	}
	return nil, archive.ErrNotFound
}

// newMod writes a mod with the given files and loads it.
func newMod(t *testing.T, id string, files map[string]string) Mod {
	t.Helper()
	dir := filepath.Join(t.TempDir(), id)
	for name, content := range files {
		path := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	m, err := Load(dir)
	if err != nil {
		t.Fatal(err)
	}
	return m
}

func contents(t *testing.T, c *Changes) map[string]string {
	t.Helper()
	got := map[string]string{}
	for name, f := range c.Files {
		data := f.Data
		if f.Path != "" {
			var err error
			if data, err = os.ReadFile(f.Path); err != nil {
				t.Fatal(err)
			}
		}
		got[name] = string(data)
	}
	return got
}

func TestPatch(t *testing.T) {
	const original = "one\ntwo\nthree\nfour"
	tests := []struct {
		name, patch, want string
	}{
		{"overwrite", "@ + f 2 0 true\nTWO", "one\nTWO\nthree\nfour"},
		{"overwrite several", "@ + f 2 0 true\nTWO\nTHREE", "one\nTWO\nTHREE\nfour"},
		{"overwrite past the end", "@ + f 4 0 true\n4\n5", "one\ntwo\nthree\n4\n5"},
		{"insert", "@ + f 2 0 false\nnew\nlines", "one\nnew\nlines\ntwo\nthree\nfour"},
		{"numbers count the original lines", "@ + f 1 0 false\nnew\n@ + f 3 0 true\nTHREE", "new\none\ntwo\nTHREE\nfour"},
		{"delete", "@ - f 2 3 true", "one\nfour"},
		{"empty", "@ - f 2 3 false", "one\n\n\nfour"},
		{"insert in front of a deleted line", "@ - f 2 0 true\n@ + f 2 0 false\nnew", "one\nnew\nthree\nfour"},
		{"comments and empty lines", "# comment\n\n@ + f 1 0 true\n# comment\nONE\n\n", "ONE\ntwo\nthree\nfour"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c, err := Merge(fakeGame{"f": original}, []Mod{newMod(t, "m", map[string]string{patchFile: tt.patch})})
			if err != nil {
				t.Fatal(err)
			}
			if got := contents(t, c)["f"]; got != tt.want {
				t.Errorf("got %q; want %q", got, tt.want)
			}
		})
	}
}

func TestPatchKeepsLineEnds(t *testing.T) {
	// The patch file has the other kind of line ends each time, as after a checkout on Windows.
	for _, tt := range []struct{ original, patch, want string }{
		{"a\r\nb\r\nc\r\n", "@ + f 2 0 true\nB\n", "a\r\nB\r\nc\r\n"},
		{"a\nb\nc\n", "@ + f 2 0 true\r\nB\r\n", "a\nB\nc\n"},
	} {
		c, err := Merge(fakeGame{"f": tt.original}, []Mod{newMod(t, "m", map[string]string{patchFile: tt.patch})})
		if err != nil {
			t.Fatal(err)
		}
		if got := contents(t, c)["f"]; got != tt.want {
			t.Errorf("got %q; want %q", got, tt.want)
		}
	}
}

func TestPatchErrors(t *testing.T) {
	for _, tt := range []struct{ name, patch, want string }{
		{"line outside of the file", "@ + f 9 0 true\nx", "lines 9 to 9 are not in f"},
		{"end before start", "@ - f 2 1 true", "lines 2 to 1"},
		{"bad header", "@ * f 1 0 true", "line 1: invalid header"},
		{"no number", "\n@ + f x 0 true", "line 2: invalid header"},
		{"no header", "text", "content without a header"},
		{"unknown file", "@ + missing 1 0 true\nx", "not in the archive"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			_, err := Merge(fakeGame{"f": "a\nb"}, []Mod{newMod(t, "m", map[string]string{
				ReadmeFile: "# Broken", patchFile: tt.patch,
			})})
			if err == nil || !strings.Contains(err.Error(), tt.want) || !strings.HasPrefix(err.Error(), "Broken: ") {
				t.Errorf("error %v; want one about %q in Broken", err, tt.want)
			}
		})
	}
	if _, err := Merge(fakeGame{}, []Mod{newMod(t, "m", map[string]string{
		patchFile: "@ + missing 1 0 true\nx",
	})}); !errors.Is(err, archive.ErrNotFound) {
		t.Errorf("error %v; want ErrNotFound", err)
	}
}

func TestMergeOrder(t *testing.T) {
	game := fakeGame{"data/AI.ini": "front=2\nbehind=2\n"}
	both := newMod(t, "both", map[string]string{patchFile: "@ + data/ai.ini 1 0 true\nfront=1\nbehind=1"})
	front := newMod(t, "front", map[string]string{patchFile: `@ + data\AI.ini 1 0 true` + "\nfront=0"})

	for _, tt := range []struct {
		mods      []Mod
		want      string
		conflicts []Conflict
	}{
		{[]Mod{both, front}, "front=0\nbehind=1\n", []Conflict{{"data/AI.ini", "front", "both"}}},
		{[]Mod{front, both}, "front=1\nbehind=1\n", []Conflict{{"data/ai.ini", "both", "front"}}},
	} {
		c, err := Merge(game, tt.mods)
		if err != nil {
			t.Fatal(err)
		}
		if len(c.Files) != 1 {
			t.Errorf("%d files changed; want 1", len(c.Files))
		}
		for _, got := range contents(t, c) {
			if got != tt.want {
				t.Errorf("got %q; want %q", got, tt.want)
			}
		}
		if !reflect.DeepEqual(c.Conflicts, tt.conflicts) {
			t.Errorf("conflicts %v; want %v", c.Conflicts, tt.conflicts)
		}
	}
}

func TestMergeFiles(t *testing.T) {
	game := fakeGame{"a.txt": "original\nlast"}
	first := newMod(t, "first", map[string]string{"source/a.txt": "first\nlast", "source/dir/b.bin": "b"})
	second := newMod(t, "second", map[string]string{"source/A.txt": "second\nlast", "source/.DS_Store": "junk"})
	patched := newMod(t, "patched", map[string]string{patchFile: "@ + a.txt 2 0 true\npatched"})

	// The patch comes first, but applies to the file that counts in the end.
	c, err := Merge(game, []Mod{patched, first, second})
	if err != nil {
		t.Fatal(err)
	}
	if got, want := contents(t, c), map[string]string{"A.txt": "second\npatched", "dir/b.bin": "b"}; !reflect.DeepEqual(got, want) {
		t.Errorf("got %q; want %q", got, want)
	}
	if want := []Conflict{{"a.txt", "second", "first"}}; !reflect.DeepEqual(c.Conflicts, want) {
		t.Errorf("conflicts %v; want %v", c.Conflicts, want)
	}
}

func TestConfig(t *testing.T) {
	mod := map[string]string{patchFile: "@ + f 1 0 true\nspeed={{.speed}}", configFile: `{"speed": 12}`}
	c, err := Merge(fakeGame{"f": "speed=1"}, []Mod{newMod(t, "m", mod)})
	if err != nil {
		t.Fatal(err)
	}
	if got := contents(t, c)["f"]; got != "speed=12" {
		t.Errorf("got %q; want speed=12", got)
	}
	mod[configFile] = `{}`
	if _, err := Merge(fakeGame{"f": "speed=1"}, []Mod{newMod(t, "m", mod)}); err == nil {
		t.Error("a missing value is not an error")
	}
}

func TestDescribe(t *testing.T) {
	m := newMod(t, "max", map[string]string{
		ReadmeFile: "# Max's Retexture mod for Moorhuhn Kart: Extra\n\n> New looks\n> for everything.\n\n**Made by:** Max\n\n**Category:** Graphics\n\n> Not this.\n",
		ScriptFile: "",
		IconFile:   "picture",
	})
	if m.Title != "Max's Retexture" || m.Description != "New looks for everything." || m.Author != "Max" ||
		m.Category != "Graphics" || !m.Script || m.Icon == "" {
		t.Errorf("got %+v", m)
	}
	if m := newMod(t, "plain", map[string]string{patchFile: ""}); m.Title != "plain" || m.Category != "" || m.Script || m.Icon != "" {
		t.Errorf("got %+v", m)
	}

	path := filepath.Join(m.Dir, IconFile)
	if err := os.WriteFile(path, []byte("another picture"), 0o644); err != nil {
		t.Fatal(err)
	}
	if changed, err := Load(m.Dir); err != nil || changed.Icon == m.Icon {
		t.Errorf("another picture has the icon %q, %v; want a new text", changed.Icon, err)
	}
}

func TestTitles(t *testing.T) {
	for heading, want := range map[string]string{
		"Crazy Powerups for Moorhuhn Kart 2 (en)":       "Crazy Powerups",
		"OP Moorhuhn for Moorhuhn Kart 4":               "OP Moorhuhn",
		"Faster Karts Moorhuhn Kart 2 (en)":             "Faster Karts",
		"New Sounds mod for Moorhuhnjagd":               "New Sounds",
		"Red Hats for Moorhuhn 3":                       "Red Hats",
		"Red Hats for Moorhuhn X":                       "Red Hats",
		"Red Hats for Moorhuhn: Das verbotene Schloss":  "Red Hats",
		"Red Hats for Schatz des Pharao":                "Red Hats",
		"Red Hats for Schatzjäger 2":                    "Red Hats",
		"Red Hats for TINcan Escape":                    "Red Hats",
		"Golden Moorhuhn":                               "Golden Moorhuhn",
		"A Hat for Moorhuhn and Friends for Moorhuhn 2": "A Hat for Moorhuhn and Friends",
	} {
		m := Mod{}
		if m.Describe("# " + heading); m.Title != want {
			t.Errorf("%q gives the title %q; want %q", heading, m.Title, want)
		}
	}
}

// The mods in this repository must stay readable.
func TestRepositoryMods(t *testing.T) {
	games, err := os.ReadDir("../../mods")
	if err != nil {
		t.Fatal(err)
	}
	for _, game := range games {
		if !game.IsDir() {
			continue
		}
		mods, err := List(filepath.Join("../../mods", game.Name()))
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range mods {
			if m.Title == m.ID || m.Description == "" || strings.Contains(m.Title, "Moorhuhn Kart") {
				t.Errorf("%s/%s has the title %q and the description %q", game.Name(), m.ID, m.Title, m.Description)
			}
			data, err := readPatch(m.Dir)
			if errors.Is(err, os.ErrNotExist) {
				continue
			}
			if err != nil {
				t.Errorf("%s: %v", m.ID, err)
			}
			if _, err := parsePatches(data); err != nil {
				t.Errorf("%s: %v", m.ID, err)
			}
		}
	}
}
