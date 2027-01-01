package library

import (
	"crypto/sha1"
	"encoding/json"
	"errors"
	"fmt"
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

	"github.com/moorhuhn-os/restomod/internal/archive"
	"github.com/moorhuhn-os/restomod/internal/game"
	"github.com/moorhuhn-os/restomod/internal/mod"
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
	if !g.OtherVersion {
		t.Error("the exe of the test counts as the known version")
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

func TestSetValues(t *testing.T) {
	data, games := t.TempDir(), t.TempDir()
	dir := filepath.Join(games, "Moorhuhn Kart 2")
	installKart2(t, dir)
	config := filepath.Join(data, officialMods, "mhk_2", "fast", "config.json")
	write(t, config, `{"unfair": true, "settings": [{"id": "speed", "default": 1, "min": 1, "max": 50, "step": 1}]}`)
	write(t, filepath.Join(filepath.Dir(config), "mod.gopatch"), "@ + karts.txt {{.speed}} 0 true\nspeed {{.speed}}")
	l := open(t, data)
	if err := l.AddFolder(games); err != nil {
		t.Fatal(err)
	}
	if err := l.SetValues("elsewhere", "fast", nil); !errors.Is(err, ErrNoGame) {
		t.Errorf("SetValues for an unknown game: %v; want ErrNoGame", err)
	}
	if err := l.SetValues(dir, "gone", nil); !errors.Is(err, ErrNoMod) {
		t.Errorf("SetValues for an unknown mod: %v; want ErrNoMod", err)
	}
	if err := l.SetValues(dir, "fast", map[string]any{"speed": 9.0, "gone": true}); err != nil {
		t.Fatal(err)
	}
	l = open(t, data)
	if err := l.AddFolder(games); err != nil {
		t.Fatal(err)
	}
	want := map[string]any{"speed": 9.0}
	if m := onlyGame(t, l).Inactive[0]; !m.Unfair || len(m.Settings) != 1 || !reflect.DeepEqual(m.Values, want) {
		t.Errorf("after a restart: %+v; want the values %v", m, want)
	}
	// The file of the game has only one line, so a changed value does not fit.
	if _, err := l.Check(dir, []string{"fast"}); err == nil {
		t.Error("Check ignores the values")
	}

	// A newer version of the mod has another setting, and the game accepts the mod again.
	write(t, config, `{"settings": [{"id": "weight", "default": true}]}`)
	write(t, filepath.Join(filepath.Dir(config), "mod.gopatch"), "")
	if _, err := l.Check(dir, []string{"fast"}); err != nil || len(onlyGame(t, l).Inactive[0].Values) != 0 {
		t.Errorf("the values of an older version still count: %v", err)
	}
	for name, remove := range map[string]func() error{
		"default": func() error { return l.SetValues(dir, "fast", map[string]any{"weight": true}) },
		"mod":     func() error { return l.RemoveMod("mhk_2", "fast") },
		"game":    func() error { return l.RemoveGame(dir) },
	} {
		l = open(t, data)
		if err := l.AddFolder(games); err != nil {
			t.Fatal(err)
		}
		write(t, config, `{"settings": [{"id": "weight", "default": true}]}`)
		if err := l.SetValues(dir, "fast", map[string]any{"weight": false}); err != nil {
			t.Fatal(err)
		}
		if err := remove(); err != nil || len(l.settings.Values) != 0 {
			t.Errorf("after removing with %s: %v, %v; want no values", name, l.settings.Values, err)
		}
	}
}

func TestBrokenMod(t *testing.T) {
	l, _, data := withGitHub(t, map[string]string{"mhk_2/a/README.md": "# A"})
	write(t, filepath.Join(data, ownMods, "mhk_2", "mine", "README.md"), "# Mine\n\n**Category:** Items")
	write(t, filepath.Join(data, ownMods, "mhk_2", "mine", "config.json"), "{")
	write(t, filepath.Join(data, ownMods, "mhk_2", "other", "README.md"), "# Other")
	g := onlyGame(t, l)
	if len(g.Inactive) != 2 || g.Inactive[1].Problem != "" {
		t.Fatalf("mods %+v; want both, and the second one without a problem", g.Inactive)
	}
	if m := g.Inactive[0]; m.Title != "Mine" || m.Category != "Items" || !strings.Contains(m.Problem, "config.json") {
		t.Errorf("the broken mod is %+v; want its description and the file with the problem", m)
	}
	if _, err := l.Check(g.Dir, []string{"mine"}); err == nil {
		t.Error("Check accepts a broken mod")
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
		entries = append(entries, entry{Path: name, Type: "blob", SHA: fmt.Sprintf("%x", sha1.Sum([]byte(content))), Size: len(content)})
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
		"mhk_2/fast/README.md":             "# Fast for Moorhuhn Kart 2\n> Quick\n\n**Category:** Items",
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
		{ID: "lua", Title: "A script", Readme: true, Script: true, Official: true, Size: 10},
		{ID: "fast", Title: "Fast", Description: "Quick", Category: "Items", Readme: true, Official: true, Size: 61},
	}
	for i := range want {
		want[i].Settings, want[i].Presets, want[i].Values = []mod.Setting{}, []mod.Preset{}, map[string]any{}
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

func exists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}

func TestRemoveGame(t *testing.T) {
	l, _, data := withGitHub(t, map[string]string{"mhk_2/a/README.md": "# A"})
	t.Setenv("HOME", t.TempDir())
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "a"); err != nil {
		t.Fatal(err)
	}
	first := onlyGame(t, l)
	own, official := filepath.Join(data, ownMods, "mhk_2"), filepath.Join(data, officialMods, "mhk_2")
	write(t, filepath.Join(own, "mine", "README.md"), "# Mine")
	write(t, filepath.Join(data, plansDir, planName(first.Dir), "restomod.log"), "")
	second := filepath.Join(t.TempDir(), "Kart 2")
	installKart2(t, second)
	if err := l.AddFolder(second); err != nil {
		t.Fatal(err)
	}
	if err := l.SetMods(first.Dir, []string{"a"}); err != nil {
		t.Fatal(err)
	}

	if err := l.RemoveGame("elsewhere"); !errors.Is(err, ErrNoGame) {
		t.Errorf("RemoveGame for an unknown game: %v; want ErrNoGame", err)
	}
	l.find(first.Dir).running = true
	if err := l.RemoveGame(first.Dir); !errors.Is(err, ErrGameInUse) {
		t.Errorf("RemoveGame while the game runs: %v; want ErrGameInUse", err)
	}
	l.find(first.Dir).running = false

	if err := l.RemoveGame(first.Dir); err != nil {
		t.Fatal(err)
	}
	if exists(filepath.Join(data, plansDir, planName(first.Dir))) {
		t.Error("the files of the last start are still there")
	}
	if g := onlyGame(t, l); g.Dir != second || !exists(own) || !exists(official) {
		t.Errorf("left is %s, its mods exist: %v, %v; want the other copy with all mods", g.Dir, exists(own), exists(official))
	}

	if err := l.RemoveGame(second); err != nil {
		t.Fatal(err)
	}
	if exists(own) || exists(official) || len(l.settings.Versions) != 0 {
		t.Errorf("mods exist: %v, %v, versions %v; want nothing", exists(own), exists(official), l.settings.Versions)
	}
	if !exists(filepath.Join(first.Dir, "MHK2-XXL.exe")) {
		t.Error("RemoveGame deleted the game itself")
	}
	if err := l.DownloadMod(t.Context(), "mhk_2", "a"); err != nil || exists(official) {
		t.Errorf("a download that ends after the removal: %v, left a mod: %v", err, exists(official))
	}

	// Neither this nor the next start of the app finds the games again, until the user adds their folder.
	l.Scan()
	repository := l.repository
	again := open(t, data)
	again.repository = repository
	again.Scan()
	for name, l := range map[string]*Library{"scan": l, "restart": again} {
		if games, err := l.Games(); err != nil || len(games) != 0 {
			t.Errorf("after a %s there are %d games, %v; want none", name, len(games), err)
		}
	}
	if err := again.AddFolder(filepath.Dir(first.Dir)); err != nil {
		t.Fatal(err)
	}
	if g := onlyGame(t, again); g.Dir != first.Dir || len(g.Active) != 0 || ids(g.Inactive)[0] != "a" || g.Inactive[0].Downloaded {
		t.Errorf("after adding the folder again: %+v; want the game like a new one", g)
	}
}

func TestReadme(t *testing.T) {
	l, g, data := withGitHub(t, map[string]string{
		"mhk_2/fast/README.md": "# Fast\n\n> Quick\n\n**Made by:** Me\n\n**Category:** Items\n\n## More\n\n# Again",
		"mhk_2/plain/a.txt":    "",
	})
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	readme := func(want string) {
		t.Helper()
		if got, err := l.Readme(t.Context(), "mhk_2", "fast"); err != nil || got != want {
			t.Errorf("Readme() = %q, %v; want %q", got, err, want)
		}
	}
	readme("<blockquote>\n<p>Quick</p>\n</blockquote>\n<h2>More</h2>\n<h1>Again</h1>\n")
	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); err != nil {
		t.Fatal(err)
	}
	g.broken = "mhk_2/fast/README.md"
	readme("<blockquote>\n<p>Quick</p>\n</blockquote>\n<h2>More</h2>\n<h1>Again</h1>\n")
	write(t, filepath.Join(data, ownMods, "mhk_2", "fast", "README.md"), "# Own\nText")
	readme("<p>Text</p>\n")
	for _, id := range []string{"plain", "gone", "..", "../mhk_2/fast"} {
		if got, err := l.Readme(t.Context(), "mhk_2", id); !errors.Is(err, ErrNoMod) {
			t.Errorf("Readme(%q) = %q, %v; want ErrNoMod", id, got, err)
		}
	}
}

// A README can come from a stranger, and a script in the window could call all functions of the app.
func TestRenderReadme(t *testing.T) {
	const base = website + "mhk_2/a/"
	for markdown, want := range map[string]string{
		"<script>alert(1)</script>":           "<!-- raw HTML omitted -->\n",
		"a <img src=x onerror=alert(1)> b":    "<p>a <!-- raw HTML omitted --> b</p>\n",
		"[a](javascript:alert(1))":            "<p>a</p>\n",
		"[a](JaVaScript&#58;alert(1))":        "<p>a</p>\n",
		"[a](data:text/html,x)":               "<p>a</p>\n",
		"[*a*][1]\n\n[1]: file:///etc/passwd": "<p><em>a</em></p>\n",
		"<javascript:alert(1)>":               "<p>javascript:alert(1)</p>\n",
		"<a@b.cd>":                            "<p>a@b.cd</p>\n",
		"![a](https://b.cd/x.png)":            "<p>a</p>\n",
		"[![a](x.png)](javascript:b) `<b>`":   "<p>a <code>&lt;b&gt;</code></p>\n",
		"[a](init.lua \"x\")":                 `<p><a href="` + base + `init.lua" title="` + base + `init.lua">a</a></p>` + "\n",
		"[a](https://b.cd/?x=\"onclick=\"y)":  `<p><a href="https://b.cd/?x=%22onclick=%22y" title="https://b.cd/?x=%22onclick=%22y">a</a></p>` + "\n",
		"https://b.cd":                        `<p><a href="https://b.cd">https://b.cd</a></p>` + "\n",
	} {
		if got, err := renderReadme(markdown, base); err != nil || got != want {
			t.Errorf("%s\ngives %q, %v\nwant  %q", markdown, got, err, want)
		}
	}
}

func TestIcons(t *testing.T) {
	l, g, data := withGitHub(t, map[string]string{
		"mhk_2/fast/README.md": "# Fast", "mhk_2/fast/icon.png": "first", "mhk_2/plain/README.md": "# Plain",
	})
	icon := func(want string) {
		t.Helper()
		if got, err := l.Icon(t.Context(), "mhk_2", "fast"); err != nil || string(got) != want {
			t.Errorf("Icon() = %q, %v; want %q", got, err, want)
		}
	}
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	mods := onlyGame(t, l).Inactive
	if mods[0].Icon == "" || mods[1].Icon != "" {
		t.Errorf("icons %q and %q; want only one for the first mod", mods[0].Icon, mods[1].Icon)
	}
	icon("first")
	g.broken = "mhk_2/fast/icon.png"
	icon("first") // without internet

	g.commit, g.broken, g.files["mhk_2/fast/icon.png"] = "c2", "", "second"
	if err := l.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if now := onlyGame(t, l).Inactive[0].Icon; now == mods[0].Icon {
		t.Error("another picture has the same icon text, so the app would show the old one")
	}
	icon("second")
	if err := l.DownloadMod(t.Context(), "mhk_2", "fast"); err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(data, officialMods, "mhk_2", "fast", "icon.png"), "downloaded")
	icon("downloaded")
	write(t, filepath.Join(data, ownMods, "mhk_2", "fast", "icon.png"), "own")
	icon("own")

	write(t, filepath.Join(data, ownMods, "icon.png"), "outside")
	for _, name := range [][2]string{{"mhk_2", "plain"}, {"mhk_2", "gone"}, {"mhk_2", ".."}, {"..", "mods"}, {"mhk_2", "../mhk_2/fast"}, {"mhk_2", ""}} {
		if got, err := l.Icon(t.Context(), name[0], name[1]); !errors.Is(err, ErrNoMod) {
			t.Errorf("Icon(%q, %q) = %q, %v; want ErrNoMod", name[0], name[1], got, err)
		}
	}
}

// The commit can be the same after an update of the app, but the old app did not read everything.
func TestListOfOlderApp(t *testing.T) {
	l, g, data := withGitHub(t, map[string]string{"mhk_2/a/README.md": "# A\n\n**Category:** Items"})
	write(t, filepath.Join(data, catalogFile), `{"commit": "c1", "mods": [{"game": "mhk_2", "mod": {"ID": "a", "Title": "A"}}]}`)
	again := open(t, data)
	again.repository = l.repository
	again.games = l.games
	if err := again.RefreshMods(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := onlyGame(t, again).Inactive[0].Category; got != "Items" {
		t.Errorf("the category is %q at commit %s; want Items", got, g.commit)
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
