// Command restomod unpacks and packs the archives of the supported games.
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"

	"github.com/moorhuhn-os/restomod/internal/archive"
	"github.com/moorhuhn-os/restomod/internal/game"
	"github.com/moorhuhn-os/restomod/internal/mod"
	"github.com/spf13/cobra"
)

// dinoAliens is a game that works with unpack and pack only.
const dinoAliens = "dino_aliens"

const gameFolders = "\nTiger and Chicken, TINcan Escape and Das verbotene Schloss have more than one archive. For them, the\n" +
	"archive is the game folder, or a folder for the new files. The archive of Moorhuhn Atlantis is da_data.idx."

func main() {
	if err := command().Execute(); err != nil {
		os.Exit(1)
	}
}

func command() *cobra.Command {
	root := &cobra.Command{
		Use:          "restomod",
		Short:        "Unpack, pack and mod the archives of old games",
		Long:         "Unpack, pack and mod the archives of old games.\nMore information is at https://github.com/moorhuhn-os/restomod",
		SilenceUsage: true,
	}
	root.AddCommand(
		&cobra.Command{
			Use:   "games",
			Short: "List the supported games",
			Args:  cobra.NoArgs,
			Run: func(cmd *cobra.Command, _ []string) {
				for _, g := range game.All {
					fmt.Fprintf(cmd.OutOrStdout(), "%-15s %s\n", g.ID, g.Name)
				}
				fmt.Fprintf(cmd.OutOrStdout(), "%-15s Dino and Aliens (unpack and pack only)\n", dinoAliens)
			},
		},
		&cobra.Command{
			Use:   "unpack <game> <archive> <folder>",
			Short: "Unpack an archive into a folder",
			Long:  "Unpack an archive into a folder." + gameFolders,
			Args:  cobra.ExactArgs(3),
			RunE:  func(_ *cobra.Command, args []string) error { return unpack(args[0], args[1], args[2]) },
		},
		&cobra.Command{
			Use:   "pack <game> <archive> <folder>",
			Short: "Pack a folder into a new archive",
			Long:  "Pack a folder into a new archive.\nThe folder needs all files of the game, as unpack writes them." + gameFolders,
			Args:  cobra.ExactArgs(3),
			RunE:  func(_ *cobra.Command, args []string) error { return pack(args[0], args[1], args[2]) },
		},
		withSettings(&cobra.Command{
			Use:   "packmod <game> <original archive> <new archive> <mod>...",
			Short: "Write a complete archive with mods",
			Long:  "Write a complete archive with mods.\nWhen two mods change the same thing, the later one wins." + gameFolders,
			Args:  cobra.MinimumNArgs(4),
			RunE: func(cmd *cobra.Command, args []string) error {
				return packMods(cmd, args, func(d *game.Data, files map[string]archive.File) ([]game.Part, error) {
					return d.Replace(files)
				})
			},
		}),
		withSettings(&cobra.Command{
			Use:   "overlay <game> <original archive> <new archive> <mod>...",
			Short: "Write a small archive with only the files that mods change",
			Long: "Write a small archive with only the files that mods change.\n" +
				"Moorhuhn Kart 2 loads it as data/mhk2-99.dat and Moorhuhn Kart Thunder as data.s01, on top of the\n" +
				"original archive. The other games cannot do that.",
			Args: cobra.MinimumNArgs(4),
			RunE: func(cmd *cobra.Command, args []string) error {
				g, err := game.ByID(args[0])
				if err != nil {
					return err
				}
				if g.Overlay == "" {
					return fmt.Errorf("%s loads only its own archive, use packmod", g.Name)
				}
				return packMods(cmd, args, func(_ *game.Data, files map[string]archive.File) ([]game.Part, error) {
					return g.Create(files)
				})
			},
		}),
	)
	return root
}

const settingsFlag = "settings"

func withSettings(cmd *cobra.Command) *cobra.Command {
	cmd.Flags().String(settingsFlag, "", `JSON file with changed settings, like {"values": {"<mod>": {"<setting>": 1}}}`)
	return cmd
}

// changedValues reads the file of the flag for settings. The first key is the ID of a mod.
func changedValues(cmd *cobra.Command) (map[string]map[string]any, error) {
	path, err := cmd.Flags().GetString(settingsFlag)
	if err != nil || path == "" {
		return nil, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var settings struct {
		Values map[string]map[string]any `json:"values"`
	}
	if err := json.Unmarshal(data, &settings); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return settings.Values, nil
}

func unpack(id, path, dir string) error {
	if id == dinoAliens {
		return archive.UnpackDino(path, dir)
	}
	g, err := game.ByID(id)
	if err != nil {
		return err
	}
	data, err := g.Open(path)
	if err != nil {
		return err
	}
	defer data.Close()
	return data.Unpack(dir)
}

func pack(id, path, dir string) error {
	if id == dinoAliens {
		return archive.PackDino(dir, path)
	}
	g, err := game.ByID(id)
	if err != nil {
		return err
	}
	files, err := archive.FilesIn(dir)
	if err != nil {
		return err
	}
	parts, err := g.Create(files)
	if err != nil {
		return err
	}
	return g.Write(parts, path)
}

type buildFunc func(*game.Data, map[string]archive.File) ([]game.Part, error)

func packMods(cmd *cobra.Command, args []string, build buildFunc) error {
	g, err := game.ByID(args[0])
	if err != nil {
		return err
	}
	original, target := args[1], args[2]
	if same, err := sameFile(original, target); err != nil {
		return err
	} else if same {
		return fmt.Errorf("%s is the original, choose another name for the new one", target)
	}
	data, err := g.Open(original)
	if err != nil {
		return err
	}
	defer data.Close()

	values, err := changedValues(cmd)
	if err != nil {
		return err
	}
	mods, err := loadMods(cmd, args[3:], values)
	if err != nil {
		return err
	}
	changes, err := mod.Merge(data, mods)
	if err != nil {
		return err
	}
	for _, c := range changes.Conflicts {
		fmt.Fprintf(cmd.ErrOrStderr(), "warning: %s replaces a change of %s in %s\n", c.Mod, c.Over, c.File)
	}
	parts, err := build(data, changes.Files)
	if err != nil {
		return err
	}
	if err := g.Write(parts, target); err != nil {
		return err
	}
	var size int64
	for _, p := range parts {
		size += p.Size()
	}
	fmt.Fprintf(cmd.OutOrStdout(), "%s: %d changed files, %d bytes\n", target, len(changes.Files), size)
	return nil
}

func loadMods(cmd *cobra.Command, dirs []string, values map[string]map[string]any) ([]mod.Mod, error) {
	var mods []mod.Mod
	for _, dir := range dirs {
		if _, err := os.Stat(dir); err != nil {
			return nil, err
		}
		m, err := mod.Load(filepath.Clean(dir))
		if err != nil {
			return nil, fmt.Errorf("%s: %w", m.Title, err)
		}
		m.Values = m.Config.Changed(values[m.ID])
		if m.Script {
			fmt.Fprintf(cmd.ErrOrStderr(), "warning: the script of %s only runs from the app\n", m.Title)
		}
		mods = append(mods, m)
	}
	return mods, nil
}

func sameFile(a, b string) (bool, error) {
	first, err := os.Stat(a)
	if err != nil {
		return false, err
	}
	second, err := os.Stat(b)
	if os.IsNotExist(err) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	return os.SameFile(first, second), nil
}
