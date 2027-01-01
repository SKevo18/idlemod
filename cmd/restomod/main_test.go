package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func run(t *testing.T, args ...string) (string, error) {
	t.Helper()
	var out bytes.Buffer
	cmd := command()
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(args)
	err := cmd.Execute()
	return out.String(), err
}

func write(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, path string) string {
	t.Helper()
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(content)
}

func TestCommands(t *testing.T) {
	for _, id := range []string{"mhk_1", "mhk_2", "mhk_3", "mhk_4", "mh_1", "mh_2", "mh_x", "mh_wanted", "mh_atlantis", "mha", "mha_2"} {
		t.Run(id, func(t *testing.T) {
			dir := t.TempDir()
			path := func(name string) string { return filepath.Join(dir, name) }
			write(t, path("game/a.txt"), "one\ntwo")
			write(t, path("game/b.bin"), "same")
			write(t, path("first/mod.gopatch"), "@ + a.txt 1 0 true\nfirst")
			write(t, path("second/mod.gopatch"), "@ + a.txt 1 0 true\nsecond")

			for _, args := range [][]string{
				{"pack", id, path("game.idx"), path("game")},
				{"packmod", id, path("game.idx"), path("modded.idx"), path("first"), path("second")},
				{"unpack", id, path("modded.idx"), path("modded")},
			} {
				out, err := run(t, args...)
				if err != nil {
					t.Fatalf("%s: %v", args[0], err)
				}
				if args[0] == "packmod" && !strings.Contains(out, "second replaces a change of first in a.txt") {
					t.Errorf("packmod does not warn about the conflict: %q", out)
				}
			}
			if got := read(t, path("modded/a.txt")) + "|" + read(t, path("modded/b.bin")); got != "second\ntwo|same" {
				t.Errorf("got %q", got)
			}
			if files, err := os.ReadDir(path("modded")); err != nil || len(files) != 2 {
				t.Errorf("the modded archive has %d files, %v; want 2", len(files), err)
			}

			_, err := run(t, "overlay", id, path("game.idx"), path("overlay.dat"), path("first"))
			if hasOverlay := id == "mhk_2" || id == "mhk_4"; (err == nil) != hasOverlay {
				t.Fatalf("overlay: %v", err)
			} else if !hasOverlay {
				return
			}
			if _, err := run(t, "unpack", id, path("overlay.dat"), path("overlay")); err != nil {
				t.Fatal(err)
			}
			if files, err := os.ReadDir(path("overlay")); err != nil || len(files) != 1 {
				t.Errorf("the overlay has %d files, %v; want only the changed one", len(files), err)
			}
		})
	}
}

func TestSeveralArchives(t *testing.T) {
	dir := t.TempDir()
	path := func(name string) string { return filepath.Join(dir, name) }
	write(t, path("files/media/packs/Textures.zip/0.dds"), "texture")
	write(t, path("files/media/lvls/001.scene"), "one\ntwo")
	write(t, path("mod/source/media/packs/Textures.zip/0.dds"), "red")
	write(t, path("mod/mod.gopatch"), "@ + media/lvls/001.scene 2 0 true\nthree")
	for _, args := range [][]string{
		{"pack", "tincan_escape", path("game"), path("files")},
		{"packmod", "tincan_escape", path("game"), path("modded"), path("mod")},
		{"unpack", "tincan_escape", path("modded"), path("result")},
	} {
		if _, err := run(t, args...); err != nil {
			t.Fatalf("%s: %v", args[0], err)
		}
	}
	if got := read(t, path("result/media/packs/Textures.zip/0.dds")) + "|" + read(t, path("result/media/lvls/001.scene")); got != "red|one\nthree" {
		t.Errorf("got %q", got)
	}
}

func TestSettingsFlag(t *testing.T) {
	dir := t.TempDir()
	path := func(name string) string { return filepath.Join(dir, name) }
	write(t, path("game/a.txt"), "speed 1.0")
	write(t, path("fast/config.json"), `{"settings": [{"id": "speed", "default": 1, "min": 1, "max": 9, "step": 1}]}`)
	write(t, path("fast/mod.gopatch"), "@ + a.txt 1 0 true\nspeed {{.speed}}")
	write(t, path("settings.json"), `{"values": {"fast": {"speed": 5}}}`)
	if _, err := run(t, "pack", "mhk_2", path("game.dat"), path("game")); err != nil {
		t.Fatal(err)
	}
	for _, command := range []string{"packmod", "overlay"} {
		target, result := path(command+".dat"), path(command)
		if _, err := run(t, command, "--settings", path("settings.json"), "mhk_2", path("game.dat"), target, path("fast")); err != nil {
			t.Fatalf("%s: %v", command, err)
		}
		if _, err := run(t, "unpack", "mhk_2", target, result); err != nil {
			t.Fatal(err)
		}
		if got := read(t, filepath.Join(result, "a.txt")); got != "speed 5" {
			t.Errorf("%s writes %q; want the value of the file", command, got)
		}
	}
	if _, err := run(t, "packmod", "--settings", path("gone.json"), "mhk_2", path("game.dat"), path("x"), path("fast")); err == nil {
		t.Error("a missing file with settings is no error")
	}
}

func TestPackModKeepsTheOriginal(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "game/a.bin"), "x")
	write(t, filepath.Join(dir, "mod/source/a.bin"), "y")
	original := filepath.Join(dir, "game.dat")
	if _, err := run(t, "pack", "mhk_2", original, filepath.Join(dir, "game")); err != nil {
		t.Fatal(err)
	}
	before := read(t, original)
	if _, err := run(t, "packmod", "mhk_2", original, original, filepath.Join(dir, "mod")); err == nil {
		t.Error("packmod overwrites the original archive")
	}
	if _, err := run(t, "packmod", "mhk_3", original, filepath.Join(dir, "new"), filepath.Join(dir, "mod")); err == nil {
		t.Error("packmod takes the archive of another game")
	}
	if read(t, original) != before {
		t.Error("the original archive changed")
	}
}
