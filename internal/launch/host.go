package launch

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
)

// A host runs Windows programs, either Windows itself or a wine prefix.
type host struct {
	prefix string // empty on Windows
	wine   []string
	env    []string
}

// ErrNoWine is returned when there is nothing that can run a game.
var ErrNoWine = errors.New("no Wine or CrossOver found for this game, choose a Wine program in the settings")

// Wine is a Wine that the user chose. The zero value means that the place of a game decides.
type Wine struct {
	Program string `json:"program"`
	Prefix  string `json:"prefix"` // empty for the default prefix of Wine
}

// NewWine checks what the user chose. The program can also be a macOS app that contains Wine.
func NewWine(program, prefix string) (Wine, error) {
	if program == "" {
		return Wine{}, nil
	}
	var err error
	if program, err = absolute(program); err != nil {
		return Wine{}, err
	}
	if filepath.Ext(program) == ".app" {
		// Both the builds of WineHQ and others have it there.
		program = filepath.Join(program, "Contents/Resources/wine/bin/wine")
	}
	if info, err := os.Stat(program); err != nil || !info.Mode().IsRegular() || info.Mode().Perm()&0o111 == 0 {
		return Wine{}, fmt.Errorf("there is no Wine program at %s", program)
	}
	if prefix == "" {
		return Wine{Program: program}, nil
	}
	if prefix, err = absolute(prefix); err != nil {
		return Wine{}, err
	}
	if info, err := os.Stat(filepath.Join(prefix, "drive_c")); err != nil || !info.IsDir() {
		return Wine{}, fmt.Errorf("%s is not a Wine prefix, because it has no folder drive_c", prefix)
	}
	return Wine{program, prefix}, nil
}

// absolute returns the full path for a path that the user typed.
func absolute(path string) (string, error) {
	if rest, ok := strings.CutPrefix(path, "~/"); ok {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", err
		}
		return filepath.Join(home, rest), nil
	}
	return filepath.Abs(path)
}

// hostOf returns the host for a game folder.
func hostOf(dir string, chosen Wine) (*host, error) {
	if runtime.GOOS == "windows" {
		return &host{}, nil
	}
	prefix, bottle := prefixOf(dir)
	if chosen.Program != "" {
		// A bottle of CrossOver is only for CrossOver.
		if prefix == "" || bottle {
			prefix = chosen.Prefix
		}
		if prefix == "" {
			home, err := os.UserHomeDir()
			if err != nil {
				return nil, err
			}
			prefix = filepath.Join(home, ".wine")
		}
		return newHost(chosen.Program, prefix), nil
	}
	if prefix == "" {
		return nil, errors.New("the game is not in a CrossOver bottle or a Wine prefix, choose a Wine program in the settings")
	}
	if bottle {
		wine, err := crossOver()
		if err != nil {
			return nil, err
		}
		return &host{prefix: prefix, wine: []string{wine, "--bottle", filepath.Base(prefix), "--no-gui"}}, nil
	}
	wine, err := exec.LookPath("wine")
	if err != nil {
		return nil, ErrNoWine
	}
	return newHost(wine, prefix), nil
}

func newHost(wine, prefix string) *host {
	return &host{prefix: prefix, wine: []string{wine}, env: []string{"WINEPREFIX=" + prefix}}
}

// prefixOf returns the prefix that a folder is in, and whether it is a bottle of CrossOver.
func prefixOf(dir string) (prefix string, bottle bool) {
	before, _, ok := strings.Cut(filepath.ToSlash(dir)+"/", "/drive_c/")
	if !ok {
		return "", false
	}
	prefix = filepath.FromSlash(before)
	_, err := os.Stat(filepath.Join(prefix, "cxbottle.conf"))
	return prefix, err == nil
}

// crossOver returns the path of CrossOver's wine.
func crossOver() (string, error) {
	const inBundle = "CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine"
	candidates := []string{"/Applications/" + inBundle, "/opt/cxoffice/bin/wine"}
	if home, err := os.UserHomeDir(); err == nil {
		candidates = append(candidates, filepath.Join(home, "Applications", inBundle), filepath.Join(home, "cxoffice/bin/wine"))
	}
	for _, path := range candidates {
		if _, err := os.Stat(path); err == nil {
			return path, nil
		}
	}
	return "", ErrNoWine
}

// path returns the Windows path of a file. In a prefix, drive C is drive_c and drive Z is the whole file system.
func (h *host) path(file string) string {
	if h.prefix == "" {
		return file
	}
	drive := "Z:"
	if inside, ok := strings.CutPrefix(file, filepath.Join(h.prefix, "drive_c")+"/"); ok {
		drive, file = "C:", "/"+inside
	}
	return drive + strings.ReplaceAll(file, "/", `\`)
}

func (h *host) command(args []string) *exec.Cmd {
	args = append(h.wine[:len(h.wine):len(h.wine)], args...)
	cmd := exec.Command(args[0], args[1:]...)
	if h.env != nil {
		cmd.Env = append(os.Environ(), h.env...)
	}
	hideConsole(cmd)
	return cmd
}
