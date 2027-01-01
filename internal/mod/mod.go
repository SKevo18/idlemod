// Package mod loads mods and merges them into the files of a game.
//
// A mod is a folder. Its README.md describes it, the folder source holds whole files for the game's archive,
// mod.gopatch holds changes to single lines, and init.lua is a script that runs inside the game.
package mod

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// Files that every reader of a mod folder knows.
const (
	ReadmeFile = "README.md"
	ScriptFile = "init.lua"
	IconFile   = "icon.png"
)

const (
	sourceDir  = "source"
	patchFile  = "mod.gopatch"
	configFile = "config.json"
)

// A Mod is a mod folder.
type Mod struct {
	ID          string // the name of the folder
	Dir         string
	Title       string
	Description string
	Author      string
	Category    string
	Readme      bool   // it has a README.md
	Script      bool   // it has a script
	Icon        string // another text for each version of its picture, or empty without one
	Config      Config
	Values      map[string]any // the values that the user changed, as Config.Changed returns them
	Version     string         // the hash of its folder in Git, for a mod from the app's list
	Edited      bool           // its files are not the ones of the version
	Problem     string         // why Merge refuses the mod, or empty
}

// Unfair tells whether the mod makes races against others unfair with its values.
func (m Mod) Unfair() bool { return m.Config.Unfair && len(m.Values) > 0 }

// ValueTexts returns the changed values as texts.
func (m Mod) ValueTexts() map[string]string {
	texts := make(map[string]string, len(m.Values))
	for id, value := range m.Values {
		if n, ok := value.(float64); ok {
			value = number(n)
		}
		texts[id] = fmt.Sprint(value)
	}
	return texts
}

// Load reads the description of the mod in a folder. With an error, the mod has what could be read before it.
func Load(dir string) (Mod, error) {
	m := Mod{ID: filepath.Base(dir), Dir: dir, Title: filepath.Base(dir)}
	readme, err := os.ReadFile(filepath.Join(dir, ReadmeFile))
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return m, err
	}
	m.Readme = err == nil
	m.Describe(string(readme))
	if m.Script, err = exists(filepath.Join(dir, ScriptFile)); err != nil {
		return m, err
	}
	icon, err := os.Stat(filepath.Join(dir, IconFile))
	if err == nil {
		m.Icon = fmt.Sprintf("%x-%x", icon.ModTime().UnixNano(), icon.Size())
	} else if !errors.Is(err, fs.ErrNotExist) {
		return m, err
	}
	m.Config, err = readConfig(dir)
	return m, err
}

// List loads all mods in a folder, sorted by title. Folders with a leading dot are left out. A missing folder has no
// mods. A mod that cannot be loaded has a Problem, so that the others still work.
func List(dir string) ([]Mod, error) {
	folders, err := os.ReadDir(dir)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var mods []Mod
	for _, f := range folders {
		path := filepath.Join(dir, f.Name())
		// Stat follows links, so a mod in development can be linked into the folder.
		if info, err := os.Stat(path); err != nil || !info.IsDir() || strings.HasPrefix(f.Name(), ".") {
			continue
		}
		m, err := Load(path)
		if err != nil {
			m.Problem = err.Error()
		}
		mods = append(mods, m)
	}
	slices.SortStableFunc(mods, func(a, b Mod) int {
		return strings.Compare(strings.ToLower(a.Title), strings.ToLower(b.Title))
	})
	return mods, nil
}

// gameSuffix is the end of titles such as "Crazy Powerups for Moorhuhn Kart 2 (en)". A Moorhuhn alone can also be what
// the mod is about.
var gameSuffix = regexp.MustCompile(`(?i)(\s+mod)?(\s+Moorhuhn Kart|\s+for\s+(` +
	`Moorhuhn(jagd|:|\s+(-|\d|X\b|Kart|Winter|Wanted|Remake|Invasion|Piraten|Director|Atlantis|Schatz|Fluch|Tiger))|` +
	`Schatzjäger|Schatz des|Fluch des|(Das )?Verbotene Schloss|Tiger (and|&) Chicken|TINcan)).*$`)

var (
	authorLine   = regexp.MustCompile(`(?i)^\*\*(?:made|created) by:?\*\*:?\s*(.+)$`)
	categoryLine = regexp.MustCompile(`(?i)^\*\*category:?\*\*:?\s*(.+)$`)
)

// Describe reads the README.md of a mod. It takes the title from the first heading and the description from the first
// quote. The author is in a line that starts with "**Made by:**", and the category in one with "**Category:**".
func (m *Mod) Describe(readme string) {
	var quote []string
	titled, quoted := false, false
	for line := range strings.Lines(readme) {
		line = strings.TrimSpace(line)
		if text, ok := strings.CutPrefix(line, ">"); ok && !quoted {
			quote = append(quote, strings.TrimSpace(text))
			continue
		}
		quoted = quoted || len(quote) > 0
		if title, ok := strings.CutPrefix(line, "# "); ok && !titled {
			titled = true
			m.Title = gameSuffix.ReplaceAllString(strings.TrimSpace(title), "")
		} else if author := authorLine.FindStringSubmatch(line); author != nil && m.Author == "" {
			m.Author = author[1]
		} else if category := categoryLine.FindStringSubmatch(line); category != nil && m.Category == "" {
			m.Category = category[1]
		}
	}
	m.Description = strings.Join(quote, " ")
}

// Body returns the README.md of a mod without what Describe reads into the title, the author and the category.
func Body(readme string) string {
	var body strings.Builder
	titled := false
	for line := range strings.Lines(readme) {
		trimmed := strings.TrimSpace(line)
		isTitle := !titled && strings.HasPrefix(trimmed, "# ")
		titled = titled || isTitle
		if !isTitle && !authorLine.MatchString(trimmed) && !categoryLine.MatchString(trimmed) {
			body.WriteString(line)
		}
	}
	return body.String()
}

func exists(path string) (bool, error) {
	_, err := os.Stat(path)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	return err == nil, err
}
