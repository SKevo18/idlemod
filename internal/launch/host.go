package launch

import (
	"errors"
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

// ErrNoWine is returned when a game in a wine prefix has no wine to run with.
var ErrNoWine = errors.New("no wine or CrossOver found for this game")

// hostOf returns the host for a game folder.
func hostOf(dir string) (*host, error) {
	if runtime.GOOS == "windows" {
		return &host{}, nil
	}
	before, _, ok := strings.Cut(filepath.ToSlash(dir)+"/", "/drive_c/")
	if !ok {
		return nil, errors.New("the game is not in a CrossOver bottle or a wine prefix")
	}
	h := &host{prefix: filepath.FromSlash(before)}
	if _, err := os.Stat(filepath.Join(h.prefix, "cxbottle.conf")); err == nil {
		wine, err := crossOver()
		if err != nil {
			return nil, err
		}
		h.wine = []string{wine, "--bottle", filepath.Base(h.prefix), "--no-gui"}
		return h, nil
	}
	wine, err := exec.LookPath("wine")
	if err != nil {
		return nil, ErrNoWine
	}
	h.wine = []string{wine}
	h.env = []string{"WINEPREFIX=" + h.prefix}
	return h, nil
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
