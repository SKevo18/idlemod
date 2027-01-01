package game

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

func install(t *testing.T, id, dir string) {
	t.Helper()
	g, err := ByID(id)
	if err != nil {
		t.Fatal(err)
	}
	i := Install{g, dir}
	if err := os.MkdirAll(filepath.Dir(i.DataPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	parts, err := archive.Create(g.Format, map[string]archive.File{"a.bin": {Data: []byte("x")}})
	if err != nil {
		t.Fatal(err)
	}
	if err := archive.WriteParts(parts, i.DataPath()); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, strings.ToUpper(g.Exe)), nil, 0o755); err != nil {
		t.Fatal(err)
	}
}

func TestFind(t *testing.T) {
	root := t.TempDir()
	want := map[string]string{}
	for i, g := range All {
		dir := filepath.Join(root, "Games", "Game "+string(rune('A'+i)))
		install(t, g.ID, dir)
		want[dir] = g.ID
	}
	install(t, "mhk_2", filepath.Join(root, "windows", "Kart"))
	install(t, "mhk_2", filepath.Join(root, "1", "2", "3", "Kart"))
	// The exe alone is not a game.
	empty := filepath.Join(root, "Games", "Empty")
	if err := os.MkdirAll(empty, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(empty, "mhk4.exe"), nil, 0o755); err != nil {
		t.Fatal(err)
	}

	got := map[string]string{}
	for _, i := range Find([]string{root, filepath.Join(root, "Games"), filepath.Join(root, "missing")}, 3) {
		if got[i.Dir] != "" {
			t.Errorf("%s is found twice", i.Dir)
		}
		got[i.Dir] = i.ID
		if _, err := os.Stat(i.ExePath()); err != nil {
			t.Error(err)
		}
	}
	for dir, id := range want {
		if got[dir] != id {
			t.Errorf("%s is %q; want %q", dir, got[dir], id)
		}
	}
	if len(got) != len(want) {
		t.Errorf("found %d games; want %d", len(got), len(want))
	}
}

func TestByID(t *testing.T) {
	if g, err := ByID("mhk_thunder"); err != nil || g.ID != "mhk_4" {
		t.Errorf("ByID(mhk_thunder) = %q, %v", g.ID, err)
	}
	if _, err := ByID("tetris"); err == nil {
		t.Error("ByID(tetris) succeeds")
	}
	var ids []string
	for _, g := range All {
		ids = append(append(ids, g.ID), g.Aliases...)
	}
	slices.Sort(ids)
	if len(slices.Compact(slices.Clone(ids))) != len(ids) {
		t.Errorf("an ID is used twice: %q", ids)
	}
}
