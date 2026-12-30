// Package game knows the supported games and finds their installations.
package game

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/SKevo18/idlemod/internal/archive"
)

// A Game is a supported game.
type Game struct {
	ID      string // also the name of its folder in mods
	Aliases []string
	Name    string
	Exe     string // name of the exe
	Data    string // path of the archive in the game folder, with forward slashes
	Format  archive.Format
	// Overlay is an archive that the game loads on top of Data, if it can do that.
	Overlay string
}

// All are the supported games. Dino and Aliens is missing, because its data is not a single archive.
var All = []Game{
	{ID: "mhk", Name: "Moorhuhn Kart", Exe: "MHK-XXL.exe", Data: "mhk.dat", Format: archive.Zip},
	{
		ID: "mhk_1", Aliases: []string{"mhk_extra", "mhke"}, Name: "Moorhuhn Kart Extra",
		Exe: "MHKE-XXL.exe", Data: "mhke.dat", Format: archive.Zip,
	},
	{
		ID: "mhk_2", Name: "Moorhuhn Kart 2",
		Exe: "MHK2-XXL.exe", Data: "data/mhk2-00.dat", Format: archive.Table, Overlay: "data/mhk2-99.dat",
	},
	{ID: "mhk_3", Name: "Moorhuhn Kart 3", Exe: "Moorhuhn_Kart3.exe", Data: "data.sar", Format: archive.SarFront},
	{
		ID: "mhk_4", Aliases: []string{"mhk_thunder"}, Name: "Moorhuhn Kart Thunder",
		Exe: "mhk4.exe", Data: "data.sar", Format: archive.SarBack, Overlay: "data.s01",
	},
	{ID: "tincan", Name: "TINcan Race", Exe: "TINCan Race.exe", Data: "data.sar", Format: archive.SarFront},
	{ID: "mhdc", Name: "Moorhuhn Director's Cut", Exe: "mhdc.exe", Data: "data.sar", Format: archive.SarBack},
	{ID: "schatzjaeger", Name: "Schatzjäger", Exe: "start.exe", Data: "data/datafile.dat", Format: archive.Table},
	{ID: "schatzjaeger_2", Name: "Schatzjäger 2", Exe: "Schatzjaeger2.exe", Data: "data/datafile.dat", Format: archive.Table},
	{ID: "schatzjaeger_3", Name: "Schatzjäger 3", Exe: "Schatzjaeger3.exe", Data: "data/datafile.dat", Format: archive.Table},
}

// ByID returns the game with an ID or an alias.
func ByID(id string) (Game, error) {
	i := slices.IndexFunc(All, func(g Game) bool { return g.ID == id || slices.Contains(g.Aliases, id) })
	if i < 0 {
		ids := make([]string, len(All))
		for i, g := range All {
			ids[i] = g.ID
		}
		return Game{}, fmt.Errorf("unknown game %q, the known games are %s", id, strings.Join(ids, ", "))
	}
	return All[i], nil
}

// An Install is a game on this computer.
type Install struct {
	Game
	Dir string
}

// ExePath returns the path of the game's exe.
func (i Install) ExePath() string { return filepath.Join(i.Dir, i.Exe) }

// DataPath returns the path of the game's archive.
func (i Install) DataPath() string { return filepath.Join(i.Dir, filepath.FromSlash(i.Data)) }

// At returns the game in a folder.
func At(dir string) (Install, bool) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return Install{}, false
	}
	for _, g := range All {
		for _, e := range entries {
			if e.IsDir() || !strings.EqualFold(e.Name(), g.Exe) {
				continue
			}
			// The file systems of wine prefixes can be case-sensitive.
			g.Exe = e.Name()
			install := Install{g, dir}
			if a, err := archive.Open(install.DataPath()); err == nil {
				matches := a.Format == g.Format
				if a.Close() == nil && matches {
					return install, true
				}
			}
		}
	}
	return Install{}, false
}

// skipped are folders that hold no games but many files.
var skipped = []string{"windows", "programdata", "users", "node_modules", "$recycle.bin", "system volume information"}

// Find searches folders for games, down to the given number of levels.
func Find(roots []string, levels int) []Install {
	var found []Install
	for _, root := range roots {
		// Folders that cannot be read are skipped, so the walk itself never fails.
		_ = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				return fs.SkipDir
			}
			if !d.IsDir() {
				return nil
			}
			if path != root && (strings.HasPrefix(d.Name(), ".") || slices.Contains(skipped, strings.ToLower(d.Name()))) {
				return fs.SkipDir
			}
			if install, ok := At(path); ok {
				if !slices.ContainsFunc(found, func(i Install) bool { return i.Dir == path }) {
					found = append(found, install)
				}
				return fs.SkipDir
			}
			below, err := filepath.Rel(root, path)
			if err != nil || (below != "." && strings.Count(below, string(filepath.Separator))+1 >= levels) {
				return fs.SkipDir
			}
			return nil
		})
	}
	return found
}
