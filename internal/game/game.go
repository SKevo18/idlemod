// Package game knows the supported games and finds their installations.
package game

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

// A Game is a supported game.
type Game struct {
	ID      string // also the name of its folder in mods
	Aliases []string
	Name    string
	Exe     string // name of the exe
	Data    string // path of the archive in the game folder, with forward slashes
	Format  archive.Format
	// Paths are the files and folders with the data of a game that has more than one archive. Data is then only one of
	// the archives, which all have the same format and extension.
	Paths []string
	// Overlay is an archive that the game loads on top of Data, if it can do that.
	Overlay string
}

// All are the supported games. Dino and Aliens is missing, because it works with other tools only.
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

	{ID: "mh_1", Name: "Moorhuhnjagd", Exe: "Moorhuhn.exe", Data: "MOORHUHN.DAT", Format: archive.Jagd},
	{ID: "mh_2", Name: "Moorhuhn 2", Exe: "Moorhuhn2.exe", Data: "moorhuhn2.wtn", Format: archive.Wtn},
	{ID: "mh_winter", Name: "Moorhuhn Winter", Exe: "MoorhuhnWinter.exe", Data: "moorhuhnwinter.dat", Format: archive.BlockWinter},
	{ID: "mh_3", Name: "Moorhuhn 3", Exe: "Moorhuhn3.exe", Data: "moorhuhn3.dat", Format: archive.Block3},
	{ID: "mh_x", Name: "Moorhuhn X", Exe: "MHX-XXL.exe", Data: "data/moorhuhnx.dat", Format: archive.BlockX},
	{ID: "mh_wanted", Name: "Moorhuhn Wanted", Exe: "MHW-XXL.exe", Data: "MHW.dat", Format: archive.Wanted},
	{ID: "mh_remake", Name: "Moorhuhn Remake", Exe: "MoorhuhnRemake.exe", Data: "data/MHRemake.dat", Format: archive.BlockRemake},
	{ID: "mh_invasion", Name: "Moorhuhn Invasion", Exe: "MoorhuhnInvasion.exe", Data: "data/datafile.dat", Format: archive.BlockInvasion},
	{ID: "mh_piraten", Name: "Moorhuhn Piraten", Exe: "MoorhuhnPiraten.exe", Data: "data/datafile.dat", Format: archive.BlockPiraten},
	{ID: "mhdc", Name: "Moorhuhn Director's Cut", Exe: "mhdc.exe", Data: "data.sar", Format: archive.SarBack},

	{ID: "mha", Name: "Moorhuhn: Schatz des Pharao", Exe: "MHA-XXL.exe", Data: "mha.dat", Format: archive.DrivePharao},
	{ID: "mha_2", Name: "Moorhuhn: Fluch des Goldes", Exe: "mha2.exe", Data: "mha2.dat", Format: archive.DriveFluch},
	{ID: "schatzjaeger", Name: "Schatzjäger", Exe: "start.exe", Data: "data/datafile.dat", Format: archive.Table},
	{ID: "schatzjaeger_2", Name: "Schatzjäger 2", Exe: "Schatzjaeger2.exe", Data: "data/datafile.dat", Format: archive.Table},
	{ID: "schatzjaeger_3", Name: "Schatzjäger 3", Exe: "Schatzjaeger3.exe", Data: "data/datafile.dat", Format: archive.Table},
	{ID: "mh_atlantis", Name: "Moorhuhn Atlantis", Exe: "mhatlantis.exe", Data: "da_data.idx", Format: archive.Atlantis},
	{
		ID: "mh_schloss", Name: "Moorhuhn: Das verbotene Schloss", Exe: "MH-DvS.exe",
		Data: "MH-DvS_language.pack", Format: archive.Shark3D, Paths: []string{"MH-DvS.pack", "MH-DvS_language.pack"},
	},
	{
		ID: "tiger_and_chicken", Name: "Moorhuhn: Tiger and Chicken", Exe: "TigerAndChicken.exe",
		Data: "pkg/data_bin.zip", Format: archive.PlainZip, Paths: []string{"audio", "pkg"},
	},

	{
		ID: "tincan_escape", Name: "TINcan Escape", Exe: "TINcanEscape.exe",
		Data: "media/packs/Textures.zip", Format: archive.PlainZip, Paths: []string{"media"},
	},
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

// at returns the game in a folder with the given entries.
func at(dir string, entries []os.DirEntry) (Install, bool) {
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
		found = search(root, levels, found)
	}
	return found
}

// search adds the games in a folder to the found ones. Folders that cannot be read have no games.
func search(dir string, levels int, found []Install) []Install {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return found
	}
	if install, ok := at(dir, entries); ok {
		if !slices.ContainsFunc(found, func(i Install) bool { return i.Dir == dir }) {
			found = append(found, install)
		}
		return found
	}
	if levels == 0 {
		return found
	}
	for _, e := range entries {
		if e.IsDir() && !strings.HasPrefix(e.Name(), ".") && !slices.Contains(skipped, strings.ToLower(e.Name())) {
			found = search(filepath.Join(dir, e.Name()), levels-1, found)
		}
	}
	return found
}
