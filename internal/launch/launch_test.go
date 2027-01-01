package launch

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/archive"
	"github.com/moorhuhn-os/restomod/internal/game"
	"github.com/moorhuhn-os/restomod/internal/mod"
)

func writeFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func loadMod(t *testing.T, id string, files map[string]string) mod.Mod {
	t.Helper()
	dir := filepath.Join(t.TempDir(), id)
	for name, content := range files {
		writeFile(t, filepath.Join(dir, name), content)
	}
	m, err := mod.Load(dir)
	if err != nil {
		t.Fatal(err)
	}
	return m
}

// installKart2 makes a small Moorhuhn Kart 2 in a folder.
func installKart2(t *testing.T, dir string) game.Install {
	t.Helper()
	g, err := game.ByID("mhk_2")
	if err != nil {
		t.Fatal(err)
	}
	install := game.Install{Game: g, Dir: dir}
	files := map[string]archive.File{
		"data/karts.txt": {Data: []byte("speed 1\r\nweight 1\r\n")},
		"data/a.bmp":     {Data: bytes.Repeat([]byte("abcdefg"), 5000)},
		"data/b.bmp":     {Data: bytes.Repeat([]byte("0123456789"), 9000)},
	}
	parts, err := archive.Create(g.Format, files)
	if err != nil {
		t.Fatal(err)
	}
	writeFile(t, install.ExePath(), "")
	if err := os.MkdirAll(filepath.Dir(install.DataPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := archive.WriteParts(parts, install.DataPath()); err != nil {
		t.Fatal(err)
	}
	return install
}

func testMods(t *testing.T) []mod.Mod {
	return []mod.Mod{
		loadMod(t, "fast", map[string]string{"mod.gopatch": "@ + data/karts.txt 1 0 true\nspeed 9"}),
		loadMod(t, "faster", map[string]string{"mod.gopatch": "@ + data/karts.txt 1 0 true\nspeed 99"}),
		loadMod(t, "look", map[string]string{
			"source/data/a.bmp":        strings.Repeat("new", 4000),
			"source/data/new/file.txt": "added",
		}),
	}
}

// served puts the archive together from the manifest, as the runtime does.
func served(t *testing.T, p *Plan) []byte {
	t.Helper()
	manifest, err := os.ReadFile(p.Manifest)
	if err != nil {
		t.Fatal(err)
	}
	base, err := os.ReadFile(p.Install.DataPath())
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(p.Dir, dataName))
	if err != nil {
		t.Fatal(err)
	}
	header, pieces, _ := strings.Cut(string(manifest), "\n")
	if header != `file data\mhk2-00.dat` {
		t.Errorf("the manifest starts with %q", header)
	}
	var whole []byte
	for line := range strings.Lines(pieces) {
		var kind string
		var offset, size int
		if _, err := fmt.Sscan(line, &kind, &offset, &size); err != nil {
			t.Fatalf("line %q: %v", line, err)
		}
		source := map[string][]byte{"base": base, "data": data}[kind]
		whole = append(whole, source[offset:offset+size]...)
	}
	return whole
}

func TestPrepare(t *testing.T) {
	install := installKart2(t, t.TempDir())
	original, err := os.ReadFile(install.DataPath())
	if err != nil {
		t.Fatal(err)
	}
	plan, err := Prepare(install, "", testMods(t), filepath.Join(t.TempDir(), "plan"))
	if err != nil {
		t.Fatal(err)
	}
	if want := (mod.Conflict{File: "data/karts.txt", Mod: "faster", Over: "fast"}); len(plan.Conflicts) != 1 || plan.Conflicts[0] != want {
		t.Errorf("conflicts %v; want %v", plan.Conflicts, want)
	}

	path := filepath.Join(t.TempDir(), "served.dat")
	writeFile(t, path, string(served(t, plan)))
	a, err := archive.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer a.Close()
	for name, want := range map[string]string{
		"data/karts.txt":    "speed 99\r\nweight 1\r\n",
		"data/a.bmp":        strings.Repeat("new", 4000),
		"data/b.bmp":        strings.Repeat("0123456789", 9000),
		"data/new/file.txt": "added",
	} {
		if got, err := a.ReadFile(name); err != nil || string(got) != want {
			t.Errorf("%s = %.30q, %v; want %.30q", name, got, err, want)
		}
	}
	if now, err := os.ReadFile(install.DataPath()); err != nil || !bytes.Equal(now, original) {
		t.Error("the archive of the game changed")
	}
}

func TestPrepareWithoutFiles(t *testing.T) {
	install := installKart2(t, t.TempDir())
	script := loadMod(t, "script", map[string]string{"init.lua": ""})
	plan, err := Prepare(install, "", []mod.Mod{script}, filepath.Join(t.TempDir(), "plan"))
	if err != nil {
		t.Fatal(err)
	}
	if plan.Manifest != "" || len(plan.Scripts) != 1 || plan.Scripts[0] != script.Dir {
		t.Errorf("plan %+v; want only the script", plan)
	}
}

func TestPrepareSettings(t *testing.T) {
	install := installKart2(t, filepath.Join(t.TempDir(), "drive_c", "Kart 2"))
	config := `{"unfair": true, "settings": [{"id": "speed", "default": 1, "min": 1, "max": 5000000, "step": 1}]}`
	changed := loadMod(t, "changed", map[string]string{"README.md": "# Changed", "init.lua": "", "config.json": config})
	same := loadMod(t, "same", map[string]string{"README.md": "# F\xfcr \"alle\"", "init.lua": "", "config.json": config})
	same.Version, same.Edited = "12ab", true
	for _, test := range []struct {
		values map[string]any
		want   string
	}{
		{map[string]any{"speed": 2500000.0}, `{"game":"mhk_2","setup":"{\"exe\":\"ab12\",\"mods\":[` +
			`{\"id\":\"changed\",\"title\":\"Changed\",\"values\":{\"speed\":\"2500000\"}},` +
			`{\"id\":\"same\",\"title\":\"Fr \\\"alle\\\"\",\"version\":\"12ab\",\"edited\":true}]}",` +
			`"unfair":["Changed"],"values":{"changed":{"speed":2500000}}}`},
		{map[string]any{}, `{"game":"mhk_2","setup":"{\"exe\":\"ab12\",\"mods\":[{\"id\":\"changed\",\"title\":\"Changed\"},` +
			`{\"id\":\"same\",\"title\":\"Fr \\\"alle\\\"\",\"version\":\"12ab\",\"edited\":true}]}",` +
			`"unfair":[],"values":{}}`},
	} {
		changed.Values = test.values
		plan, err := Prepare(install, "ab12", []mod.Mod{changed, same}, filepath.Join(t.TempDir(), "plan"))
		if err != nil {
			t.Fatal(err)
		}
		cmd, err := plan.Command("launch.exe", Wine{Program: "wine"})
		if err != nil {
			t.Fatal(err)
		}
		args := strings.Join(cmd.Args, " ")
		if flag := strings.Index(args, "--settings"); flag < 0 || flag > strings.Index(args, "MHK2") {
			t.Errorf("the command is %q; want the settings before the game", args)
		}
		if got, err := os.ReadFile(filepath.Join(plan.Dir, settingsName)); err != nil || string(got) != test.want {
			t.Errorf("settings %s, %v; want %s", got, err, test.want)
		}
	}
}

func TestOtherExe(t *testing.T) {
	install := installKart2(t, t.TempDir())
	hash, err := OtherExe(install)
	if errors.Is(err, ErrNoRuntime) {
		t.Skip(err)
	}
	if want := fmt.Sprintf("%x", sha256.Sum256(nil)); err != nil || hash != want {
		t.Errorf("OtherExe = %q, %v; want %q", hash, err, want)
	}
	if install.Game, err = game.ByID("tincan"); err != nil {
		t.Fatal(err)
	}
	if hash, err := OtherExe(install); err != nil || hash != "" {
		t.Errorf("OtherExe of a game without a known version = %q, %v; want nothing", hash, err)
	}
}

func TestPrepareSeveralFiles(t *testing.T) {
	g, err := game.ByID("tincan_escape")
	if err != nil {
		t.Fatal(err)
	}
	install := game.Install{Game: g, Dir: t.TempDir()}
	writeFile(t, filepath.Join(install.Dir, "media/sfx/a.ogg"), "old")
	writeFile(t, filepath.Join(install.Dir, "media/sfx/b.ogg"), "same")
	look := loadMod(t, "look", map[string]string{"source/media/sfx/a.ogg": "new sound"})
	plan, err := Prepare(install, "", []mod.Mod{look}, filepath.Join(t.TempDir(), "plan"))
	if err != nil {
		t.Fatal(err)
	}
	manifest, err := os.ReadFile(plan.Manifest)
	if want := "file media\\sfx\\a.ogg\ndata 0 9\n"; err != nil || string(manifest) != want {
		t.Errorf("manifest %q, %v; want %q", manifest, err, want)
	}
	unknown := loadMod(t, "unknown", map[string]string{"source/media/sfx/c.ogg": "x"})
	if _, err := Prepare(install, "", []mod.Mod{unknown}, filepath.Join(t.TempDir(), "plan")); err == nil {
		t.Error("a new file outside of an archive is accepted")
	}
}

func TestExtractRemovesOldScripts(t *testing.T) {
	dir := t.TempDir()
	old, saved := filepath.Join(dir, "lua/games/mhk_2.lua"), filepath.Join(dir, "data/multiplayer.json")
	writeFile(t, old, "")
	writeFile(t, saved, "{}")
	launcher, err := Extract(dir)
	if errors.Is(err, ErrNoRuntime) {
		t.Skip(err)
	}
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(old); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("a script of an older version is still there: %v", err)
	}
	for _, path := range []string{launcher, saved, filepath.Join(dir, "lua/restomod/init.lua"), filepath.Join(dir, "lua/games/mhk_2/init.lua")} {
		if _, err := os.Stat(path); err != nil {
			t.Error(err)
		}
	}
}

func TestProblems(t *testing.T) {
	plan := &Plan{Dir: t.TempDir()}
	if got := plan.Problems(); len(got) != 1 {
		t.Errorf("problems without a log: %q; want one", got)
	}
	writeFile(t, filepath.Join(plan.Dir, logName), strings.Join([]string{
		"12:00:00.000 restomod runtime, C:\\error\\game.exe",
		"12:00:00.001 error: mod a not loaded: no reason",
		"12:00:00.002 mod loaded: b",
	}, "\r\n"))
	if got := plan.Problems(); len(got) != 1 || got[0] != "mod a not loaded: no reason" {
		t.Errorf("problems %q", got)
	}
}

func TestWindowsPaths(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("paths are Windows paths already")
	}
	h := &host{prefix: "/home/me/Bottles/Games"}
	for file, want := range map[string]string{
		"/home/me/Bottles/Games/drive_c/Games/Kart 2/a.exe": `C:\Games\Kart 2\a.exe`,
		"/home/me/mods/turbo":                               `Z:\home\me\mods\turbo`,
	} {
		if got := h.path(file); got != want {
			t.Errorf("path(%q) = %q; want %q", file, got, want)
		}
	}
}

func TestChosenWine(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("Windows needs no Wine")
	}
	home := t.TempDir()
	t.Setenv("HOME", home)
	path := func(name string) string { return filepath.Join(home, name) }
	writeFile(t, path("bin/wine"), "")
	writeFile(t, path("Wine Stable.app/Contents/Resources/wine/bin/wine"), "")
	for _, program := range []string{"bin/wine", "Wine Stable.app/Contents/Resources/wine/bin/wine"} {
		if err := os.Chmod(path(program), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	writeFile(t, path("notes.txt"), "not a program")
	writeFile(t, path("prefix/drive_c/x"), "")
	writeFile(t, path("own/drive_c/kart/x"), "")
	writeFile(t, path("bottle/cxbottle.conf"), "")

	for _, bad := range [][2]string{{"~/missing", ""}, {"~/notes.txt", ""}, {"~/bin", ""}, {"~/Other.app", ""}, {"~/bin/wine", "~/bin"}} {
		if w, err := NewWine(bad[0], bad[1]); err == nil {
			t.Errorf("NewWine(%q, %q) = %+v; want an error", bad[0], bad[1], w)
		}
	}
	if w, err := NewWine("", "~/prefix"); err != nil || w != (Wine{}) {
		t.Errorf("NewWine without a program = %+v, %v; want none", w, err)
	}
	if w, err := NewWine("~/Wine Stable.app", ""); err != nil || w.Program != path("Wine Stable.app/Contents/Resources/wine/bin/wine") {
		t.Errorf("the Wine in an app = %+v, %v", w, err)
	}

	chosen, err := NewWine("~/bin/wine", "~/prefix")
	if err != nil {
		t.Fatal(err)
	}
	for _, test := range []struct {
		name, game string
		wine       Wine
		prefix     string
	}{
		{"a game anywhere", "games/kart", chosen, "prefix"},
		{"a game in its own prefix", "own/drive_c/kart", chosen, "own"},
		{"a game in a bottle", "bottle/drive_c/kart", chosen, "prefix"},
		{"the default prefix", "games/kart", Wine{Program: chosen.Program}, ".wine"},
	} {
		h, err := hostOf(path(test.game), test.wine)
		if err != nil {
			t.Errorf("%s: %v", test.name, err)
			continue
		}
		if h.wine[0] != chosen.Program || h.prefix != path(test.prefix) || h.env[0] != "WINEPREFIX="+path(test.prefix) {
			t.Errorf("%s runs with %+v; want the prefix %s", test.name, h, test.prefix)
		}
	}
	if _, err := hostOf(path("games/kart"), Wine{}); err == nil {
		t.Error("a game outside of a prefix has a host without a chosen Wine")
	}
}

// This test runs a Windows program with the runtime. It needs i686-w64-mingw32-gcc and, unless it runs on Windows, a
// Wine prefix or a CrossOver bottle in RESTOMOD_TEST_PREFIX. RESTOMOD_TEST_WINE can name the Wine program for it.
func TestRuntimeServesArchive(t *testing.T) {
	parent := os.TempDir()
	if runtime.GOOS != "windows" {
		prefix := os.Getenv("RESTOMOD_TEST_PREFIX")
		if prefix == "" {
			t.Skip("RESTOMOD_TEST_PREFIX is not set")
		}
		parent = filepath.Join(prefix, "drive_c")
	}
	compiler, err := exec.LookPath("i686-w64-mingw32-gcc")
	if err != nil {
		t.Skip("no compiler for 32-bit Windows programs")
	}
	temp, err := os.MkdirTemp(parent, "restomod-test-")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.RemoveAll(temp) })
	launcher, err := Extract(filepath.Join(temp, "Програма"))
	if errors.Is(err, ErrNoRuntime) {
		t.Skip(err)
	}
	if err != nil {
		t.Fatal(err)
	}
	install := installKart2(t, filepath.Join(temp, "Schatzjäger Тест"))
	writeFile(t, filepath.Join(install.Dir, "other.txt"), "plain")
	// The linker cannot write to a folder with such a name.
	exe := filepath.Join(temp, "reader.exe")
	if out, err := exec.Command(compiler, "-O1", "-static", "-o", exe, "testdata/reader.c").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	if err := os.Rename(exe, install.ExePath()); err != nil {
		t.Fatal(err)
	}

	script := loadMod(t, "script", map[string]string{"init.lua": ""})
	plan, err := Prepare(install, "", append(testMods(t), script), filepath.Join(temp, "план"))
	if err != nil {
		t.Fatal(err)
	}
	cmd, err := plan.Command(launcher, Wine{Program: os.Getenv("RESTOMOD_TEST_WINE")})
	if err != nil {
		t.Fatal(err)
	}
	cmd.Dir = install.Dir
	out, err := cmd.Output()
	log, _ := os.ReadFile(filepath.Join(plan.Dir, logName))
	if err != nil || !bytes.Contains(out, []byte("ok")) {
		t.Fatalf("%v\noutput: %s\nlog: %s", err, out, log)
	}
	// Lua tries the scripts of Moorhuhn Kart 2, and this program has none of its functions.
	if problems := plan.Problems(); len(problems) != 1 || !strings.HasPrefix(problems[0], "game mhk_2 not loaded") {
		t.Errorf("problems: %q; want only the game that does not fit", problems)
	}
	if !bytes.Contains(log, []byte(filepath.Base(install.Dir)+`\data\mhk2-00.dat, `)) {
		t.Errorf("the log does not name the archive:\n%s", log)
	}
	want := served(t, plan)
	for _, name := range []string{"stdio.out", "seek.out", "position.out", "mapping.out"} {
		if got, err := os.ReadFile(filepath.Join(install.Dir, name)); err != nil || !bytes.Equal(got, want) {
			t.Errorf("%s has %d bytes that differ from the modified archive with %d bytes (%v)", name, len(got), len(want), err)
		}
	}
}
