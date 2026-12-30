package library

import (
	"encoding/json"
	"errors"
	"io"
	"maps"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"slices"
	"strings"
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
	parts, err := archive.Create(g.Format, map[string]archive.File{"karts.txt": {Data: []byte("speed 1")}})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(i.DataPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := archive.WriteParts(parts, i.DataPath()); err != nil {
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
	if g.ID != "mhk_2" || g.Dir != dir || len(g.Active) != 0 || !reflect.DeepEqual(ids(g.Inactive), []string{"broken", "faster", "fast", "script"}) {
		t.Errorf("game %+v", g)
	}
	if g.Inactive[2].Title != "Own" {
		t.Errorf("the title is %q; the user's own mod must count", g.Inactive[2].Title)
	}
	if g.Inactive[3].Usable || !g.Inactive[2].Usable {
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
	if g := onlyGame(t, l); !reflect.DeepEqual(ids(g.Active), []string{"faster", "fast"}) || !reflect.DeepEqual(ids(g.Inactive), []string{"broken", "script"}) {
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

// fakeGitHub serves files of the repository as GitHub does.
type fakeGitHub struct {
	t      *testing.T
	commit string
	files  map[string]string // path in the folder mods to content
	broken string            // a path that cannot be downloaded
	limit  bool              // there are no requests left
}

func (g *fakeGitHub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	answer := func(content string) {
		if _, err := io.WriteString(w, content); err != nil {
			g.t.Error(err)
		}
	}
	if name, ok := strings.CutPrefix(r.URL.Path, "/raw/"+g.commit+"/mods/"); ok {
		if content, ok := g.files[name]; ok && name != g.broken {
			answer(content)
			return
		}
		http.Error(w, "gone", http.StatusNotFound)
		return
	}
	switch {
	case g.limit:
		w.Header().Set("X-RateLimit-Remaining", "0")
		http.Error(w, "limit", http.StatusForbidden)
	case r.URL.Path == "/api/commits/master" && r.Header.Get("Accept") == "application/vnd.github.sha":
		answer(g.commit)
	case r.URL.Path == "/api/git/trees/"+g.commit+":mods" && r.URL.Query().Get("recursive") == "1":
		answer(g.tree())
	default:
		http.Error(w, "gone", http.StatusNotFound)
	}
}

func (g *fakeGitHub) tree() string {
	type entry struct {
		Path string `json:"path"`
		Type string `json:"type"`
		SHA  string `json:"sha"`
		Size int    `json:"size,omitempty"`
	}
	var entries []entry
	hashes := map[string]string{}
	for _, name := range slices.Sorted(maps.Keys(g.files)) {
		if parts := strings.SplitN(name, "/", 3); len(parts) == 3 {
			folder := parts[0] + "/" + parts[1]
			hashes[folder] += parts[2] + "=" + g.files[name] + ";"
		}
	}
	for folder, hash := range hashes {
		entries = append(entries, entry{Path: folder, Type: "tree", SHA: hash})
	}
	for name, content := range g.files {
		entries = append(entries, entry{Path: name, Type: "blob", Size: len(content)})
	}
	data, err := json.Marshal(map[string]any{"tree": entries})
	if err != nil {
		g.t.Error(err)
	}
	return string(data)
}

// withGitHub returns a library with one Moorhuhn Kart 2 and a repository for it.
func withGitHub(t *testing.T, files map[string]string) (*Library, *fakeGitHub, string) {
	t.Helper()
	g := &fakeGitHub{t: t, commit: "c1", files: files}
	server := httptest.NewServer(g)
	t.Cleanup(server.Close)
	data, games := t.TempDir(), t.TempDir()
	installKart2(t, filepath.Join(games, "Kart 2"))
	l := open(t, data)
	l.repository = repository{api: server.URL + "/api", raw: server.URL + "/raw"}
	if err := l.AddFolder(games); err != nil {
		t.Fatal(err)
	}
	return l, g, data
}

func read(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func TestDownloadMod(t *testing.T) {
	l, g, data := withGitHub(t, map[string]string{
		"mhk_3/README.md":                  "not a mod",
		"mhk_3/other/README.md":            "# Other",
		"mhk_2/fast/README.md":             "# Fast for Moorhuhn Kart 2\n> Quick",
		"mhk_2/fast/source/a b/50% #1.txt": "one",
		"mhk_2/fast/old.txt":               "old",
		"mhk_2/lua/README.md":              "# A script",
		"mhk_2/lua/init.lua":               "",
	})
	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); !errors.Is(err, ErrNoMod) {
		t.Errorf("a download without a list: %v; want ErrNoMod", err)
	}
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	want := []Mod{
		{ID: "lua", Title: "A script", Script: true, Official: true, Size: 10},
		{ID: "fast", Title: "Fast", Description: "Quick", Usable: true, Official: true, Size: 40},
	}
	if got := onlyGame(t, l).Inactive; !reflect.DeepEqual(got, want) {
		t.Errorf("mods in the list:\n%+v\nwant\n%+v", got, want)
	}

	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(data, officialMods, "mhk_2", "fast")
	if got := read(t, filepath.Join(dir, "source/a b/50% #1.txt")); got != "one" {
		t.Errorf("the file has %q", got)
	}
	if got, err := l.mods("mhk_2"); err != nil || len(got) != 1 {
		t.Errorf("downloaded mods: %+v, %v; want only one", got, err)
	}
	if m := onlyGame(t, l).Inactive[1]; !m.Downloaded || m.Outdated {
		t.Errorf("after the download: %+v", m)
	}

	// A new version, first with a file that is missing.
	g.commit, g.broken = "c2", "mhk_2/fast/new.txt"
	delete(g.files, "mhk_2/fast/old.txt")
	g.files["mhk_2/fast/new.txt"] = "new"
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); err == nil {
		t.Error("a download with a missing file has no error")
	}
	if m := onlyGame(t, l).Inactive[1]; read(t, filepath.Join(dir, "old.txt")) != "old" || !m.Outdated {
		t.Errorf("after a failed update: %+v; want the old version", m)
	}
	g.broken = ""
	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, "old.txt")); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("the update kept a file of the old version: %v", err)
	}
	if m := onlyGame(t, l).Inactive[1]; read(t, filepath.Join(dir, "new.txt")) != "new" || m.Outdated {
		t.Errorf("after the update: %+v", m)
	}
	if left, err := filepath.Glob(filepath.Join(data, "download-*")); err != nil || left != nil {
		t.Errorf("the downloads left %q", left)
	}

	// A path that leads out of the folder.
	g.commit = "c3"
	g.files["mhk_2/bad/../../../escaped"] = "x"
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "bad"); err == nil {
		t.Error("a file outside of the mod has no error")
	}
}

func TestRemoveMod(t *testing.T) {
	l, _, data := withGitHub(t, map[string]string{"mhk_2/a/README.md": "# A", "mhk_2/b/README.md": "# B"})
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "a"); err != nil {
		t.Fatal(err)
	}
	dir := onlyGame(t, l).Dir
	if err := l.SetMods(dir, []string{"a"}); err != nil {
		t.Fatal(err)
	}

	l.games[0].running = true
	for name, err := range map[string]error{
		"update": l.DownloadMod(t.Context(), "mhk_2", "a"),
		"remove": l.RemoveMod("mhk_2", "a"),
	} {
		if !errors.Is(err, ErrInUse) {
			t.Errorf("%s while the game runs: %v; want ErrInUse", name, err)
		}
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "b"); err != nil {
		t.Errorf("a new mod while the game runs: %v", err)
	}
	l.games[0].running = false

	if err := l.RemoveMod("mhk_2", "a"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(data, officialMods, "mhk_2", "a")); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("the mod is still there: %v", err)
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "a"); err != nil {
		t.Fatal(err)
	}
	if g := onlyGame(t, l); len(g.Active) != 0 {
		t.Errorf("a mod that was removed is active again: %+v", g.Active)
	}
}

func TestModListWithoutInternet(t *testing.T) {
	l, g, data := withGitHub(t, map[string]string{"mhk_2/a/README.md": "# A"})
	g.limit = true
	if err := l.RefreshMods(t.Context()); err == nil || !strings.Contains(err.Error(), "try again in an hour") {
		t.Errorf("without requests left: %v", err)
	}
	g.limit = false
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if again := open(t, data); again.catalog.find("mhk_2", "a") == nil {
		t.Error("the list is gone after a restart")
	}
	write(t, filepath.Join(data, catalogFile), "{")
	if again := open(t, data); len(again.catalog.Mods) != 0 {
		t.Errorf("a damaged list has %+v", again.catalog.Mods)
	}
}
