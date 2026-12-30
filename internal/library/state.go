package library

import (
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/SKevo18/idlemod/internal/mod"
)

// A Game is a game as the app shows it.
type Game struct {
	Dir      string   `json:"dir"` // also identifies the game
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	Place    string   `json:"place"` // a short form of the folder
	Icon     string   `json:"icon"`  // a data URL, or empty
	Running  bool     `json:"running"`
	Problems []string `json:"problems"`
	Active   []Mod    `json:"active"` // in their order
	Inactive []Mod    `json:"inactive"`
}

// A Mod is a mod as the app shows it.
type Mod struct {
	ID          string `json:"id"`
	Title       string `json:"title"`
	Description string `json:"description"`
	Author      string `json:"author"`
	Script      bool   `json:"script"`
	Usable      bool   `json:"usable"` // false for a script that this version of the game does not support
}

// Games returns all games with their mods.
func (l *Library) Games() ([]Game, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	games := []Game{}
	for _, e := range l.games {
		all, err := l.mods(e.ID)
		if err != nil {
			return nil, err
		}
		active, err := l.modsByID(e.ID, l.settings.Mods[e.Dir])
		if err != nil {
			return nil, err
		}
		g := Game{
			Dir:      e.Dir,
			ID:       e.ID,
			Name:     e.Name,
			Place:    place(e.Dir),
			Icon:     e.icon,
			Running:  e.running,
			Problems: append([]string{}, e.problems...),
			Active:   []Mod{},
			Inactive: []Mod{},
		}
		view := func(m mod.Mod) Mod {
			return Mod{m.ID, m.Title, m.Description, m.Author, m.Script, e.scripts || !m.Script}
		}
		for _, m := range active {
			g.Active = append(g.Active, view(m))
		}
		for _, m := range all {
			if !slices.Contains(l.settings.Mods[e.Dir], m.ID) {
				g.Inactive = append(g.Inactive, view(m))
			}
		}
		games = append(games, g)
	}
	return games, nil
}

// HasOfficialMods reports whether the official mods are downloaded.
func (l *Library) HasOfficialMods() bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	_, err := os.Stat(filepath.Join(l.dir, officialMods))
	return err == nil
}

// place shortens the folder of a game in a bottle to the name of the bottle and the last two folders.
func place(dir string) string {
	parts := strings.Split(filepath.ToSlash(dir), "/")
	short := strings.Join(parts[max(0, len(parts)-2):], "/")
	if i := slices.Index(parts, "drive_c"); i > 0 && i < len(parts)-1 {
		return parts[i-1] + ": " + strings.Join(parts[max(i+1, len(parts)-2):], "/")
	}
	return short
}
