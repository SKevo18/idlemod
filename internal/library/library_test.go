package library

import (
	"archive/zip"
	"bytes"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"testing"

	"github.com/SKevo18/idlemod/internal/archive"
	"github.com/SKevo18/idlemod/internal/game"
	"github.com/SKevo18/idlemod/internal/mod"
)

func write(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

// installKart2 makes a small Moorhuhn Kart 2 in a folder.
func installKart2(t *testing.T, dir string) {
	t.Helper()
	g, err := game.ByID("mhk_2")
	if err != nil {
		t.Fatal(err)
	}
	i := game.Install{Game: g, Dir: dir}
	write(t, i.ExePath(), "not the real exe")
	image, err := archive.Create(g.Format, map[string]archive.File{"karts.txt": {Data: []byte("speed 1")}})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(i.DataPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := image.WriteFile(i.DataPath()); err != nil {
		t.Fatal(err)
	}
}

func open(t *testing.T, dir string) *Library {
	t.Helper()
	l, err := Open(dir, func() {})
	if err != nil {
		t.Fatal(err)
	}
	return l
}

func onlyGame(t *testing.T, l *Library) Game {
	t.Helper()
	games, err := l.Games()
	if err != nil {
		t.Fatal(err)
	}
	if len(games) != 1 {
		t.Fatalf("%d games; want 1", len(games))
	}
	return games[0]
}

func ids(mods []Mod) []string {
	ids := []string{}
	for _, m := range mods {
		ids = append(ids, m.ID)
	}
	return ids
}

func TestMods(t *testing.T) {
	data, games := t.TempDir(), t.TempDir()
	dir := filepath.Join(games, "Moorhuhn Kart 2")
	installKart2(t, dir)
	for id, speed := range map[string]string{"fast": "9", "faster": "99", "broken": "9"} {
		line := "1"
		if id == "broken" {
			line = "50"
		}
		write(t, filepath.Join(data, officialMods, "mhk_2", id, "mod.gopatch"), "@ + karts.txt "+line+" 0 true\nspeed "+speed)
	}
	write(t, filepath.Join(data, officialMods, "mhk_2", "fast", "README.md"), "# Official")
	write(t, filepath.Join(data, ownMods, "mhk_2", "fast", "README.md"), "# Own")
	write(t, filepath.Join(data, ownMods, "mhk_2", "fast", "mod.gopatch"), "@ + karts.txt 1 0 true\nspeed 10")
	write(t, filepath.Join(data, ownMods, "mhk_2", "script", "init.lua"), "")

	l := open(t, data)
	if err := l.AddFolder(t.TempDir()); !errors.Is(err, ErrNoGame) {
		t.Errorf("AddFolder without games: %v; want ErrNoGame", err)
	}
	if err := l.AddFolder(games); err != nil {
		t.Fatal(err)
	}
	g := onlyGame(t, l)
	if g.ID != "mhk_2" || g.Dir != dir || len(g.Active) != 0 || !reflect.DeepEqual(ids(g.Inactive), []string{"fast", "script", "broken", "faster"}) {
		t.Errorf("game %+v", g)
	}
	if g.Inactive[0].Title != "Own" {
		t.Errorf("the title is %q; the user's own mod must count", g.Inactive[0].Title)
	}
	if g.Inactive[1].Usable || !g.Inactive[0].Usable {
		t.Error("a script must not be usable with an unknown exe, other mods must be")
	}

	if err := l.SetMods(dir, []string{"faster", "gone", "fast"}); err != nil {
		t.Fatal(err)
	}
	conflicts, err := l.Check(dir, []string{"faster", "gone", "fast"})
	if want := []mod.Conflict{{File: "karts.txt", Mod: "fast", Over: "faster"}}; err != nil || !reflect.DeepEqual(conflicts, want) {
		t.Errorf("Check() = %v, %v; want %v", conflicts, err, want)
	}

	// The next start of the app knows the folder and the order.
	t.Setenv("HOME", t.TempDir())
	l = open(t, data)
	l.Scan()
	if g := onlyGame(t, l); !reflect.DeepEqual(ids(g.Active), []string{"faster", "fast"}) || !reflect.DeepEqual(ids(g.Inactive), []string{"script", "broken"}) {
		t.Errorf("active %q, inactive %q", ids(g.Active), ids(g.Inactive))
	}

	if err := l.SetMods(dir, []string{"broken"}); err != nil {
		t.Fatal(err)
	}
	if _, err := l.Check(dir, []string{"broken"}); err == nil {
		t.Error("Check accepts a mod that does not fit the game")
	}
	if err := l.Play(dir); err == nil {
		t.Error("Play starts with a mod that does not fit the game")
	}
	if g := onlyGame(t, l); g.Running {
		t.Error("the game counts as running after a failed start")
	}
	if err := l.SetMods("elsewhere", nil); !errors.Is(err, ErrNoGame) {
		t.Errorf("SetMods for an unknown game: %v; want ErrNoGame", err)
	}
}

func TestScanFindsBottles(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("there are no bottles on Windows")
	}
	home := t.TempDir()
	t.Setenv("HOME", home)
	installKart2(t, filepath.Join(home, ".wine/drive_c/Program Files (x86)/Moorhuhn Complete/Moorhuhn Kart 2"))
	l := open(t, t.TempDir())
	l.Scan()
	l.Scan()
	if g := onlyGame(t, l); g.Place != ".wine: Moorhuhn Complete/Moorhuhn Kart 2" {
		t.Errorf("place %q", g.Place)
	}
}

func TestSetWine(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("Windows needs no Wine")
	}
	data := t.TempDir()
	wine := filepath.Join(t.TempDir(), "wine")
	write(t, wine, "")
	l := open(t, data)
	if err := l.SetWine(wine, ""); err == nil {
		t.Error("SetWine accepts a file that is not a program")
	}
	if err := os.Chmod(wine, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := l.SetWine(wine, ""); err != nil {
		t.Fatal(err)
	}
	if got := open(t, data).Wine().Program; got != wine {
		t.Errorf("after a restart, the program is %q; want %q", got, wine)
	}
	if err := l.SetWine("", ""); err != nil || l.Wine().Program != "" {
		t.Errorf("SetWine without a program: %v, %+v", err, l.Wine())
	}
}

func TestDamagedSettings(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, settingsFile), "{")
	if _, err := Open(dir, nil); err == nil {
		t.Error("Open replaces damaged settings without a word")
	}
}

func zipOf(t *testing.T, files map[string]string) []byte {
	t.Helper()
	var buffer bytes.Buffer
	z := zip.NewWriter(&buffer)
	for name, content := range files {
		w, err := z.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(content)); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	return buffer.Bytes()
}

func TestDownloadMods(t *testing.T) {
	var content []byte
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		if content == nil {
			http.Error(w, "gone", http.StatusNotFound)
			return
		}
		if _, err := w.Write(content); err != nil {
			t.Error(err)
		}
	}))
	defer server.Close()

	dir := t.TempDir()
	l := open(t, dir)
	mods := filepath.Join(dir, officialMods)
	write(t, filepath.Join(mods, "mhk_2/old/README.md"), "old")

	for name, bad := range map[string][]byte{
		"missing":          nil,
		"no ZIP file":      []byte("hello"),
		"no mods":          zipOf(t, map[string]string{"idlemod-master/README.md": ""}),
		"outside of mods":  zipOf(t, map[string]string{"idlemod-master/mods/../../../escaped": ""}),
		"outside of files": zipOf(t, map[string]string{"idlemod-master/mods//escaped": ""}),
	} {
		content = bad
		if err := l.downloadMods(t.Context(), server.URL); err == nil {
			t.Errorf("%s: no error", name)
		}
		if _, err := os.Stat(filepath.Join(mods, "mhk_2/old/README.md")); err != nil {
			t.Fatalf("%s: a failed download removed the old mods", name)
		}
	}

	content = zipOf(t, map[string]string{
		"idlemod-master/README.md":              "not a mod",
		"idlemod-master/mods/mhk_2/a/README.md": "# A",
		"idlemod-master/mods/mhk_3/b/README.md": "# B",
	})
	if err := l.downloadMods(t.Context(), server.URL); err != nil {
		t.Fatal(err)
	}
	for id, want := range map[string]string{"mhk_2": "A", "mhk_3": "B"} {
		if got, err := l.mods(id); err != nil || len(got) != 1 || got[0].Title != want {
			t.Errorf("mods of %s: %+v, %v; want only %s", id, got, err, want)
		}
	}
	if left, err := filepath.Glob(filepath.Join(dir, "download-*")); err != nil || left != nil {
		t.Errorf("the download left %q", left)
	}
}
