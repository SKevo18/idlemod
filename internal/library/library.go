// Package library is the state behind the app, which is the games on this computer, their mods and what runs.
package library

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"

	"github.com/moorhuhn-os/restomod/internal/game"
	"github.com/moorhuhn-os/restomod/internal/launch"
	"github.com/moorhuhn-os/restomod/internal/mod"
)

const (
	settingsFile = "settings.json"
	ownMods      = "mods" // mods of the user
	runtimeDir   = "runtime"
	plansDir     = "plans"
)

// ErrNoGame is returned for a folder without a supported game.
var ErrNoGame = errors.New("there is no supported game in this folder")

// settings are what stays between two starts of the app.
type settings struct {
	Folders  []string             `json:"folders"`  // folders that the user added
	Removed  []string             `json:"removed"`  // game folders that a scan leaves out, because the user removed them
	Mods     map[string][]string  `json:"mods"`     // game folder to the IDs of its active mods, in order
	Values   map[string]modValues `json:"values"`   // game folder to the changed settings of its mods
	Versions map[string]string    `json:"versions"` // game and mod ID to the version of a downloaded mod
	Wine     launch.Wine          `json:"wine"`
}

// modValues has the changed settings of each mod by its ID.
type modValues map[string]map[string]any

// A Library holds the games and mods. Its methods can be called from several goroutines.
type Library struct {
	dir        string
	changed    func()
	repository repository

	mu       sync.Mutex
	settings settings
	catalog  catalog
	games    []*entry
}

// entry is a game with what is only known at run time.
type entry struct {
	game.Install
	icon     string
	scripts  bool // scripts work with this exe
	running  bool
	problems []string // of the last run
}

// Open loads the settings from a folder, which it creates if needed. It calls changed when a game ends.
func Open(dir string, changed func()) (*Library, error) {
	l := &Library{dir: dir, changed: changed, repository: github}
	if err := os.MkdirAll(filepath.Join(dir, ownMods), 0o755); err != nil {
		return nil, err
	}
	if err := l.loadSettings(); err != nil {
		return nil, err
	}
	return l, l.loadCatalog()
}

func (l *Library) loadSettings() error {
	l.settings = settings{
		Mods:     map[string][]string{},
		Values:   map[string]modValues{},
		Versions: map[string]string{},
	}
	data, err := os.ReadFile(filepath.Join(l.dir, settingsFile))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if err := json.Unmarshal(data, &l.settings); err != nil {
		return fmt.Errorf("%s: %w", settingsFile, err)
	}
	return nil
}

// save writes the settings. The caller holds the lock.
func (l *Library) save() error { return l.writeJSON(settingsFile, l.settings) }

// writeJSON replaces a file in the folder of the library. The caller holds the lock.
func (l *Library) writeJSON(name string, value any) error {
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	return l.writeFile(name, data)
}

// writeFile replaces a file in the folder of the library as a whole. The caller holds the lock.
func (l *Library) writeFile(name string, data []byte) error {
	path := filepath.Join(l.dir, name)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(path+".new", data, 0o644); err != nil {
		return err
	}
	return os.Rename(path+".new", path)
}

// Scan searches the usual places and the folders of the user for games.
func (l *Library) Scan() {
	l.mu.Lock()
	folders := slices.Clone(l.settings.Folders)
	l.mu.Unlock()
	l.addInstalls(game.Find(append(usualFolders(), folders...), scanLevels()))
}

// AddFolder searches a folder for games and remembers it. This also brings back games in there that the user removed.
func (l *Library) AddFolder(dir string) error {
	installs := game.Find([]string{dir}, scanLevels())
	if len(installs) == 0 {
		return ErrNoGame
	}
	if err := l.rememberFolder(dir, installs); err != nil {
		return err
	}
	l.addInstalls(installs)
	return nil
}

func (l *Library) rememberFolder(dir string, installs []game.Install) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.settings.Removed = slices.DeleteFunc(l.settings.Removed, func(removed string) bool {
		return slices.ContainsFunc(installs, func(i game.Install) bool { return i.Dir == removed })
	})
	if !slices.Contains(l.settings.Folders, dir) {
		l.settings.Folders = append(l.settings.Folders, dir)
	}
	return l.save()
}

// RemoveGame forgets a game and deletes its mods, also the user's own ones. The game itself stays on the computer.
func (l *Library) RemoveGame(dir string) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	e := l.find(dir)
	if e == nil {
		return ErrNoGame
	}
	if e.running {
		return ErrGameInUse
	}
	folders := []string{filepath.Join(plansDir, planName(dir))}
	// All copies of a game have the same mods.
	if !slices.ContainsFunc(l.games, func(other *entry) bool { return other.ID == e.ID && other != e }) {
		folders = append(folders, filepath.Join(ownMods, e.ID), filepath.Join(officialMods, e.ID))
		maps.DeleteFunc(l.settings.Versions, func(key, _ string) bool { return strings.HasPrefix(key, versionKey(e.ID, "")) })
	}
	for _, folder := range folders {
		if err := os.RemoveAll(filepath.Join(l.dir, folder)); err != nil {
			return err
		}
	}
	delete(l.settings.Mods, dir)
	delete(l.settings.Values, dir)
	l.settings.Removed = append(l.settings.Removed, dir)
	l.games = slices.DeleteFunc(l.games, func(other *entry) bool { return other == e })
	return l.save()
}

func (l *Library) addInstalls(installs []game.Install) {
	var entries []*entry
	for _, i := range installs {
		// Both are only decoration for the list, so a game without them is still useful.
		icon, _ := game.Icon(i.ExePath())
		scripts, _ := launch.SupportsScripts(i.ExePath())
		entries = append(entries, &entry{Install: i, icon: icon, scripts: scripts})
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	for _, e := range entries {
		if l.find(e.Dir) == nil && !slices.Contains(l.settings.Removed, e.Dir) {
			l.games = append(l.games, e)
		}
	}
	slices.SortFunc(l.games, func(a, b *entry) int {
		order := func(e *entry) int {
			return slices.IndexFunc(game.All, func(g game.Game) bool { return g.ID == e.ID })
		}
		if d := order(a) - order(b); d != 0 {
			return d
		}
		return strings.Compare(a.Dir, b.Dir)
	})
}

// find returns the game in a folder, or nil. The caller holds the lock.
func (l *Library) find(dir string) *entry {
	i := slices.IndexFunc(l.games, func(e *entry) bool { return e.Dir == dir })
	if i < 0 {
		return nil
	}
	return l.games[i]
}

// ModsFolder returns the folder for the user's own mods of a game.
func (l *Library) ModsFolder(gameID string) (string, error) {
	dir := filepath.Join(l.dir, ownMods, gameID)
	return dir, os.MkdirAll(dir, 0o755)
}

// mods returns the mods of a game. The user's own mod counts when it has the ID of an official one.
func (l *Library) mods(gameID string) ([]mod.Mod, error) {
	mods, err := mod.List(filepath.Join(l.dir, ownMods, gameID))
	if err != nil {
		return nil, err
	}
	official, err := mod.List(l.officialDir(gameID))
	if err != nil {
		return nil, err
	}
	for _, m := range official {
		if !slices.ContainsFunc(mods, func(own mod.Mod) bool { return own.ID == m.ID }) {
			mods = append(mods, m)
		}
	}
	return mods, nil
}

// modsByID returns mods of a game with their values, in the order of the IDs. Mods that do not exist are left out. The
// caller holds the lock.
func (l *Library) modsByID(e *entry, ids []string) ([]mod.Mod, error) {
	all, err := l.mods(e.ID)
	if err != nil {
		return nil, err
	}
	var mods []mod.Mod
	for _, id := range ids {
		if i := slices.IndexFunc(all, func(m mod.Mod) bool { return m.ID == id }); i >= 0 {
			m := all[i]
			m.Values = l.values(e, m)
			mods = append(mods, m)
		}
	}
	return mods, nil
}

// values returns the changed values of a mod that its current version knows. The caller holds the lock.
func (l *Library) values(e *entry, m mod.Mod) map[string]any {
	return m.Config.Changed(l.settings.Values[e.Dir][m.ID])
}

// setValues replaces the changed values of a mod and leaves no empty maps. The caller holds the lock.
func (l *Library) setValues(dir, modID string, values map[string]any) {
	mods := l.settings.Values[dir]
	if mods == nil {
		mods = modValues{}
		l.settings.Values[dir] = mods
	}
	mods[modID] = values
	maps.DeleteFunc(mods, func(_ string, values map[string]any) bool { return len(values) == 0 })
	if len(mods) == 0 {
		delete(l.settings.Values, dir)
	}
}

// SetMods sets the active mods of a game and their order.
func (l *Library) SetMods(dir string, ids []string) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.find(dir) == nil {
		return ErrNoGame
	}
	l.settings.Mods[dir] = slices.Clone(ids)
	return l.save()
}

// SetValues sets the values of the settings of a mod. Settings without a value get the one of the game.
func (l *Library) SetValues(dir, modID string, values map[string]any) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	e := l.find(dir)
	if e == nil {
		return ErrNoGame
	}
	mods, err := l.modsByID(e, []string{modID})
	if err != nil {
		return err
	}
	if len(mods) == 0 {
		return ErrNoMod
	}
	l.setValues(dir, modID, mods[0].Config.Changed(values))
	return l.save()
}

// Wine returns the Wine that the user chose.
func (l *Library) Wine() launch.Wine {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.settings.Wine
}

// SetWine chooses the Wine that starts all games. Without a program, the place of a game decides.
func (l *Library) SetWine(program, prefix string) error {
	wine, err := launch.NewWine(program, prefix)
	if err != nil {
		return err
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	l.settings.Wine = wine
	return l.save()
}

// Check merges mods for a game without starting it. It returns the changes that get lost, or the reason why the mods do
// not fit the game.
func (l *Library) Check(dir string, ids []string) ([]mod.Conflict, error) {
	l.mu.Lock()
	e := l.find(dir)
	if e == nil {
		l.mu.Unlock()
		return nil, ErrNoGame
	}
	mods, err := l.modsByID(e, ids)
	l.mu.Unlock()
	if err != nil || len(mods) == 0 {
		return nil, err
	}
	data, err := e.Open()
	if err != nil {
		return nil, err
	}
	defer data.Close()
	changes, err := mod.Merge(data, mods)
	if err != nil {
		return nil, err
	}
	return changes.Conflicts, nil
}

var (
	// ErrRunning is returned when a game that runs is started again.
	ErrRunning = errors.New("the game is already running")
	// ErrGameInUse is returned when a game that runs would be removed.
	ErrGameInUse = errors.New("close the game before you remove it")
)

// Play starts a game with its active mods. It returns when the game has started.
func (l *Library) Play(dir string) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	e := l.find(dir)
	if e == nil {
		return ErrNoGame
	}
	if e.running {
		return ErrRunning
	}
	mods, err := l.modsByID(e, l.settings.Mods[dir])
	if err != nil {
		return err
	}
	if !e.scripts {
		if i := slices.IndexFunc(mods, func(m mod.Mod) bool { return m.Script }); i >= 0 {
			return fmt.Errorf("%s is a script, which this version of the game does not support", mods[i].Title)
		}
	}
	if err := l.identify(e.ID, mods); err != nil {
		return err
	}
	launcher, err := launch.Extract(filepath.Join(l.dir, runtimeDir))
	if err != nil {
		return err
	}
	plan, err := launch.Prepare(e.Install, mods, filepath.Join(l.dir, plansDir, planName(dir)))
	if err != nil {
		return err
	}
	cmd, err := plan.Command(launcher, l.settings.Wine)
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	e.running, e.problems = true, nil
	go func() {
		err := cmd.Wait()
		problems := plan.Problems()
		if err != nil {
			problems = append(problems, fmt.Sprintf("The launcher failed: %v", err))
		}
		l.mu.Lock()
		e.running, e.problems = false, problems
		l.mu.Unlock()
		l.changed()
	}()
	return nil
}

// planName turns a game folder into the name of a folder.
func planName(dir string) string {
	return strings.Map(func(r rune) rune {
		if strings.ContainsRune(`/\: `, r) {
			return '_'
		}
		return r
	}, strings.Trim(dir, `/\`))
}
