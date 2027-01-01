package mod

import (
	"bytes"
	"errors"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"text/template"

	"github.com/moorhuhn-os/restomod/internal/archive"
)

// A Game gives access to the original files.
type Game interface {
	ReadFile(name string) ([]byte, error)
}

// A Conflict is a change of one mod that a later mod replaced.
type Conflict struct {
	File string `json:"file"`
	Mod  string `json:"mod"`  // the ID of the mod whose change counts
	Over string `json:"over"` // the ID of the mod whose change is lost
}

// Changes are the files that a set of mods adds to or replaces in a game's archive.
type Changes struct {
	Files     map[string]archive.File
	Conflicts []Conflict
}

// Merge combines mods. A later mod wins when two of them change the same thing.
//
// All whole files come first, in the order of the mods, and then all patches. So a patch also applies to a file that
// another mod replaced.
func Merge(game Game, mods []Mod) (*Changes, error) {
	m := merger{
		game:   game,
		files:  map[string]archive.File{},
		names:  map[string]string{},
		owners: map[string]string{},
		texts:  map[string]*text{},
	}
	for _, mod := range mods {
		if mod.Problem != "" {
			return nil, fmt.Errorf("%s: %s", mod.Title, mod.Problem)
		}
		if err := m.addFiles(mod); err != nil {
			return nil, fmt.Errorf("%s: %w", mod.Title, err)
		}
	}
	for _, mod := range mods {
		if err := m.addPatches(mod); err != nil {
			return nil, fmt.Errorf("%s: %w", mod.Title, err)
		}
	}
	for key, t := range m.texts {
		m.files[m.names[key]] = archive.File{Data: t.bytes()}
	}
	return &Changes{Files: m.files, Conflicts: m.conflicts}, nil
}

type merger struct {
	game      Game
	files     map[string]archive.File
	names     map[string]string // lower-case name to the key in files
	owners    map[string]string // lower-case name to the mod whose whole file is used
	texts     map[string]*text  // lower-case name to the patched file
	conflicts []Conflict
}

func (m *merger) addFiles(mod Mod) error {
	files, err := archive.FilesIn(filepath.Join(mod.Dir, sourceDir))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	for name, file := range files {
		key := strings.ToLower(name)
		if owner, ok := m.owners[key]; ok {
			m.conflict(m.names[key], mod.ID, owner)
			delete(m.files, m.names[key])
		}
		m.files[name], m.names[key], m.owners[key] = file, name, mod.ID
	}
	return nil
}

func (m *merger) addPatches(mod Mod) error {
	patches, err := mod.patches()
	if err != nil {
		return fmt.Errorf("%s: %w", patchFile, err)
	}
	for _, p := range patches {
		t, err := m.text(p.file)
		if err != nil {
			return err
		}
		over, err := t.apply(p, mod.ID)
		if err != nil {
			return err
		}
		for _, other := range over {
			m.conflict(p.file, mod.ID, other)
		}
	}
	return nil
}

func (m *merger) text(name string) (*text, error) {
	key := strings.ToLower(name)
	if t, ok := m.texts[key]; ok {
		return t, nil
	}
	var data []byte
	var err error
	if file, ok := m.files[m.names[key]]; ok {
		data, err = os.ReadFile(file.Path)
	} else {
		data, err = m.game.ReadFile(name)
		m.names[key] = name
	}
	if err != nil {
		return nil, err
	}
	m.texts[key] = newText(data)
	return m.texts[key], nil
}

func (m *merger) conflict(file, mod, over string) {
	c := Conflict{file, mod, over}
	if !slices.Contains(m.conflicts, c) {
		m.conflicts = append(m.conflicts, c)
	}
}

// A number prints without an exponent, which the games cannot read.
type number float64

func (n number) String() string { return strconv.FormatFloat(float64(n), 'f', -1, 64) }

var templateFuncs = template.FuncMap{
	// mul is for settings that are a factor for several lines of the game.
	"mul": func(factor number, value float64) number { return number(math.Round(float64(factor)*value*1e6) / 1e6) },
}

// patches returns what the mod changes in text files. With settings, the patch file is a template for their values.
// What is the same with the defaults stays as it is in the game.
func (m Mod) patches() ([]patch, error) {
	data, err := os.ReadFile(filepath.Join(m.Dir, patchFile))
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if len(m.Config.Settings) == 0 {
		return parsePatches(data)
	}
	t, err := template.New(patchFile).Option("missingkey=error").Funcs(templateFuncs).Parse(string(data))
	if err != nil {
		return nil, err
	}
	original, err := render(t, m.Config.all(nil))
	if err != nil {
		return nil, err
	}
	changed, err := render(t, m.Config.all(m.Values))
	if err != nil {
		return nil, err
	}
	return slices.DeleteFunc(changed, func(p patch) bool { return slices.ContainsFunc(original, p.equals) }), nil
}

func render(t *template.Template, values map[string]any) ([]patch, error) {
	var rendered bytes.Buffer
	if err := t.Execute(&rendered, values); err != nil {
		return nil, err
	}
	return parsePatches(rendered.Bytes())
}
