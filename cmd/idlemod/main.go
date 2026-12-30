// Command idlemod unpacks and packs the archives of the supported games.
package main

import (
	"fmt"
	"os"
	"path/filepath"

	"github.com/SKevo18/idlemod/internal/archive"
	"github.com/SKevo18/idlemod/internal/game"
	"github.com/SKevo18/idlemod/internal/mod"
	"github.com/spf13/cobra"
)

// dinoAliens is the one game whose data is a folder with several archives.
const dinoAliens = "dino_aliens"

func main() {
	if err := command().Execute(); err != nil {
		os.Exit(1)
	}
}

func command() *cobra.Command {
	root := &cobra.Command{
		Use:          "idlemod",
		Short:        "Unpack, pack and mod the archives of old games",
		Long:         "Unpack, pack and mod the archives of old games.\nMore information is at https://github.com/SKevo18/idlemod",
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
			Args:  cobra.ExactArgs(3),
			RunE:  func(_ *cobra.Command, args []string) error { return unpack(args[0], args[1], args[2]) },
		},
		&cobra.Command{
			Use:   "pack <game> <archive> <folder>",
			Short: "Pack a folder into a new archive",
			Long:  "Pack a folder into a new archive.\nThe folder needs all files of the game, as unpack writes them.",
			Args:  cobra.ExactArgs(3),
			RunE:  func(_ *cobra.Command, args []string) error { return pack(args[0], args[1], args[2]) },
		},
		&cobra.Command{
			Use:   "packmod <game> <original archive> <new archive> <mod>...",
			Short: "Write a complete archive with mods",
			Long:  "Write a complete archive with mods.\nWhen two mods change the same thing, the later one wins.",
			Args:  cobra.MinimumNArgs(4),
			RunE: func(cmd *cobra.Command, args []string) error {
				return packMods(cmd, args, func(a *archive.Archive, files map[string]archive.File) (*archive.Image, error) {
					return a.Replace(files)
				})
			},
		},
		&cobra.Command{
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
				return packMods(cmd, args, func(a *archive.Archive, files map[string]archive.File) (*archive.Image, error) {
					return archive.Create(a.Format, files)
				})
			},
		},
	)
	return root
}

func unpack(id, path, dir string) error {
	if id == dinoAliens {
		return archive.UnpackDino(path, dir)
	}
	a, err := openFor(id, path)
	if err != nil {
		return err
	}
	defer a.Close()
	return a.Unpack(dir)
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
	image, err := archive.Create(g.Format, files)
	if err != nil {
		return err
	}
	return image.WriteFile(path)
}

type buildFunc func(*archive.Archive, map[string]archive.File) (*archive.Image, error)

func packMods(cmd *cobra.Command, args []string, build buildFunc) error {
	original, target := args[1], args[2]
	if same, err := sameFile(original, target); err != nil {
		return err
	} else if same {
		return fmt.Errorf("%s is the original archive, choose another name for the new one", target)
	}
	a, err := openFor(args[0], original)
	if err != nil {
		return err
	}
	defer a.Close()

	var mods []mod.Mod
	for _, dir := range args[3:] {
		if _, err := os.Stat(dir); err != nil {
			return err
		}
		m, err := mod.Load(filepath.Clean(dir))
		if err != nil {
			return err
		}
		if m.Script {
			fmt.Fprintf(cmd.ErrOrStderr(), "warning: the script of %s only runs from the app\n", m.Title)
		}
		mods = append(mods, m)
	}
	changes, err := mod.Merge(a, mods)
	if err != nil {
		return err
	}
	for _, c := range changes.Conflicts {
		fmt.Fprintf(cmd.ErrOrStderr(), "warning: %s replaces a change of %s in %s\n", c.Mod, c.Over, c.File)
	}
	image, err := build(a, changes.Files)
	if err != nil {
		return err
	}
	if err := image.WriteFile(target); err != nil {
		return err
	}
	fmt.Fprintf(cmd.OutOrStdout(), "%s: %d changed files, %d bytes\n", target, len(changes.Files), image.Size())
	return nil
}

// openFor opens an archive and checks that it belongs to the game.
func openFor(id, path string) (*archive.Archive, error) {
	g, err := game.ByID(id)
	if err != nil {
		return nil, err
	}
	a, err := archive.Open(path)
	if err != nil {
		return nil, err
	}
	if a.Format != g.Format {
		a.Close()
		return nil, fmt.Errorf("%s is not an archive of %s", path, g.Name)
	}
	return a, nil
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
