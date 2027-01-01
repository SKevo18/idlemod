// Package launch starts games with mods.
//
// The game folder is never changed. A small Windows program starts the game and loads a DLL into it, which gives the
// game modified archives and runs the scripts of the mods. On macOS and Linux both run in the game's own bottle.
package launch

import (
	"bufio"
	"bytes"
	"crypto/sha256"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/archive"
	"github.com/moorhuhn-os/restomod/internal/game"
	"github.com/moorhuhn-os/restomod/internal/mod"
	"github.com/moorhuhn-os/restomod/internal/setup"
)

//go:embed all:runtime
var runtimeFiles embed.FS

const (
	launcherName = "restomod-launch.exe"
	manifestName = "files.txt"
	settingsName = "settings.json"
	dataName     = "data.bin"
	logName      = "restomod.log"
)

// ErrNoRuntime is returned by a build without the Windows programs.
var ErrNoRuntime = errors.New("this build has no runtime, run runtime/build.sh and build again")

// Extract writes the Windows programs and the scripts of the runtime into a folder and returns the path of the launcher.
func Extract(dir string) (string, error) {
	files, err := fs.Sub(runtimeFiles, "runtime")
	if err != nil {
		return "", err
	}
	if _, err := fs.Stat(files, launcherName); err != nil {
		return "", ErrNoRuntime
	}
	err = fs.WalkDir(files, ".", func(name string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		target := filepath.Join(dir, filepath.FromSlash(name))
		if d.IsDir() {
			return os.MkdirAll(target, 0o755)
		}
		content, err := fs.ReadFile(files, name)
		if err != nil {
			return err
		}
		// Files of a game that is running cannot be replaced on Windows, and do not have to be.
		if old, err := os.ReadFile(target); err == nil && bytes.Equal(old, content) {
			return nil
		}
		return os.WriteFile(target, content, 0o755)
	})
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, launcherName), removeOldScripts(files, dir)
}

// removeOldScripts deletes what an older version has left in the folder of the scripts, because Lua could find it first.
func removeOldScripts(files fs.FS, dir string) error {
	return filepath.WalkDir(filepath.Join(dir, "lua"), func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		name, err := filepath.Rel(dir, path)
		if err != nil {
			return err
		}
		if _, err := fs.Stat(files, filepath.ToSlash(name)); !errors.Is(err, fs.ErrNotExist) {
			return err
		}
		return os.Remove(path)
	})
}

// OtherExe returns the SHA-256 of the exe if it is not the version of the game that the mods are made for. It is empty
// for that version, and for a game without a known version.
func OtherExe(install game.Install) (string, error) {
	index, err := runtimeFiles.ReadFile("runtime/lua/games/index.lua")
	if err != nil {
		return "", ErrNoRuntime
	}
	if !bytes.Contains(index, fmt.Appendf(nil, "%q", install.ID)) {
		return "", nil
	}
	content, err := os.ReadFile(install.ExePath())
	if err != nil {
		return "", err
	}
	hash := fmt.Sprintf("%x", sha256.Sum256(content))
	if bytes.Contains(index, fmt.Appendf(nil, "[%q] = %q", hash, install.ID)) {
		return "", nil
	}
	return hash, nil
}

// A Plan is what a game starts with.
type Plan struct {
	Install   game.Install
	Dir       string // holds the manifest, the settings, the new data and the log
	Manifest  string // empty when no mod changes files
	Scripts   []string
	Conflicts []mod.Conflict
}

// Prepare merges the mods and writes the files for the launch into a folder. otherExe comes from OtherExe.
func Prepare(install game.Install, otherExe string, mods []mod.Mod, dir string) (*Plan, error) {
	if err := os.RemoveAll(dir); err != nil {
		return nil, err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	plan := &Plan{Install: install, Dir: dir}
	for _, m := range mods {
		if m.Script {
			plan.Scripts = append(plan.Scripts, m.Dir)
		}
	}
	if err := plan.writeSettings(otherExe, mods); err != nil {
		return nil, err
	}

	data, err := install.Open()
	if err != nil {
		return nil, err
	}
	defer data.Close()
	changes, err := mod.Merge(data, mods)
	if err != nil {
		return nil, err
	}
	plan.Conflicts = changes.Conflicts
	if len(changes.Files) == 0 {
		return plan, nil
	}
	parts, err := data.Replace(changes.Files)
	if err != nil {
		return nil, err
	}
	plan.Manifest = filepath.Join(dir, manifestName)
	return plan, writeParts(parts, plan.Manifest, filepath.Join(dir, dataName))
}

// writeSettings writes what the scripts need to know about the game and the mods. The setup is a text, because scripts
// only pass it on.
func (p *Plan) writeSettings(otherExe string, mods []mod.Mod) error {
	values, unfair := map[string]map[string]any{}, []string{}
	var used []setup.Mod
	for _, m := range mods {
		used = append(used, setup.Mod{
			ID: m.ID, Title: m.Title, Version: m.Version, Edited: m.Edited, Values: m.ValueTexts(),
		})
		if len(m.Values) > 0 {
			values[m.ID] = m.Values
		}
		if m.Unfair() {
			unfair = append(unfair, m.Title)
		}
	}
	usedJSON, err := json.Marshal(setup.New(otherExe, used))
	if err != nil {
		return err
	}
	data, err := json.Marshal(map[string]any{
		"game": p.Install.ID, "values": values, "unfair": unfair, "setup": string(usedJSON),
	})
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(p.Dir, settingsName), data, 0o644)
}

// writeParts writes the new data into one file, and a manifest that says where each piece of the game's files is.
func writeParts(parts []game.Part, manifestPath, dataPath string) error {
	data, err := os.Create(dataPath)
	if err != nil {
		return err
	}
	var manifest strings.Builder
	w := bufio.NewWriter(data)
	var offset int64
	for _, part := range parts {
		fmt.Fprintf(&manifest, "file %s\n", strings.ReplaceAll(part.Path(), "/", `\`))
		for _, p := range part.Pieces {
			if p.FromBase() {
				fmt.Fprintf(&manifest, "base %d %d\n", p.Offset, p.Size)
				continue
			}
			fmt.Fprintf(&manifest, "data %d %d\n", offset, p.Size)
			one := archive.Image{Pieces: []archive.Piece{p}}
			if _, err := one.WriteTo(w); err != nil {
				return errors.Join(err, data.Close())
			}
			offset += p.Size
		}
	}
	if err := errors.Join(w.Flush(), data.Close()); err != nil {
		return err
	}
	return os.WriteFile(manifestPath, []byte(manifest.String()), 0o644)
}

// Command returns the command that starts the game and runs until the game ends.
func (p *Plan) Command(launcher string, wine Wine) (*exec.Cmd, error) {
	host, err := hostOf(p.Install.Dir, wine)
	if err != nil {
		return nil, err
	}
	args := []string{host.path(launcher), "--log", host.path(filepath.Join(p.Dir, logName)),
		"--settings", host.path(filepath.Join(p.Dir, settingsName))}
	if p.Manifest != "" {
		args = append(args, "--files", host.path(p.Manifest))
	}
	args = append(args, host.path(p.Install.ExePath()))
	for _, dir := range p.Scripts {
		args = append(args, host.path(dir))
	}
	return host.command(args), nil
}

// Problems returns the errors that the runtime wrote into its log.
func (p *Plan) Problems() []string {
	log, err := os.ReadFile(filepath.Join(p.Dir, logName))
	if err != nil {
		return []string{"The game did not start with the runtime."}
	}
	var problems []string
	for line := range strings.Lines(string(log)) {
		if _, problem, ok := strings.Cut(strings.TrimSpace(line), " error"); ok {
			problems = append(problems, strings.TrimLeft(problem, ": "))
		}
	}
	return problems
}
