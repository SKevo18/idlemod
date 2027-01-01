package library

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/mod"
)

// The hash comes from Git itself. The names check the order, in which a folder counts as "a/".
func TestTreeHash(t *testing.T) {
	dir := t.TempDir()
	for name, content := range map[string]string{"README.md": "# A", "a.txt": "x", "a/b.txt": "y", "a-b": "z", ".DS_Store": "?"} {
		write(t, filepath.Join(dir, name), content)
	}
	hash, err := treeHash(dir)
	if got, want := fmt.Sprintf("%x", hash), "39da68bb76cb61c7a1bdcef6a668bcee3cf36221"; err != nil || got != want {
		t.Errorf("treeHash = %s, %v; want %s", got, err, want)
	}
}

func TestIdentify(t *testing.T) {
	l, _, data := withGitHub(t, map[string]string{"mhk_2/fast/README.md": "# Fast", "mhk_2/slow/README.md": "# Slow"})
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	for _, id := range []string{"fast", "slow"} {
		if err := l.DownloadMod(t.Context(), "mhk_2", id); err != nil {
			t.Fatal(err)
		}
		hash, err := treeHash(filepath.Join(data, officialMods, "mhk_2", id))
		if err != nil {
			t.Fatal(err)
		}
		l.settings.Versions[versionKey("mhk_2", id)] = fmt.Sprintf("%x", hash) // the list of the test has other ones
	}
	write(t, filepath.Join(data, officialMods, "mhk_2", "slow", "init.lua"), "-- faster")
	write(t, filepath.Join(data, ownMods, "mhk_2", "own", "README.md"), "# Own")

	mods, err := l.mods("mhk_2")
	if err != nil {
		t.Fatal(err)
	}
	if err := l.identify("mhk_2", mods); err != nil {
		t.Fatal(err)
	}
	for _, m := range mods {
		if hasVersion := m.Version != ""; hasVersion != (m.ID != "own") || m.Edited != (m.ID == "slow") {
			t.Errorf("%s has the version %q, edited %t", m.ID, m.Version, m.Edited)
		}
	}
}

// Otherwise the mods would count as edited, see treeHash.
func TestRepositoryFiles(t *testing.T) {
	err := filepath.WalkDir("../../mods", func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		info, err := d.Info()
		if err != nil {
			return err
		}
		if runtime.GOOS != "windows" && info.Mode()&0o111 != 0 {
			t.Errorf("%s is executable", path)
		}
		if strings.HasPrefix(d.Name(), ".") && d.Name() != ".DS_Store" {
			t.Errorf("%s has a leading dot", path)
		}
		return nil
	})
	if err != nil {
		t.Error(err)
	}
	if _, err := os.Stat(filepath.Join("../../mods/mhk_2/time_trials", mod.ScriptFile)); err != nil {
		t.Error(err)
	}
}
