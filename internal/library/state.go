package library

import (
	"path/filepath"
	"slices"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/mod"
)

// A Game is a game as the app shows it.
type Game struct {
	Dir          string   `json:"dir"` // also identifies the game
	ID           string   `json:"id"`
	Name         string   `json:"name"`
	Place        string   `json:"place"` // a short form of the folder
	Icon         string   `json:"icon"`  // a data URL, or empty
	Running      bool     `json:"running"`
	Problems     []string `json:"problems"`
	OtherVersion bool     `json:"otherVersion"` // the mods are made for another version of the game
	Active       []Mod    `json:"active"`       // in their order
	Inactive     []Mod    `json:"inactive"`     // also the official mods that are not downloaded, sorted by title
}

// A Mod is a mod as the app shows it.
type Mod struct {
	ID          string `json:"id"`
	Title       string `json:"title"`
	Description string `json:"description"`
	Author      string `json:"author"`
	Category    string `json:"category"` // or empty
	Icon        string `json:"icon"`     // another text for each version of its picture, or empty without one
	Script      bool   `json:"script"`
	Readme      bool   `json:"readme"` // there is a README to show
	Downloaded  bool   `json:"downloaded"`
	Official    bool   `json:"official"` // the app can download it
	Outdated    bool   `json:"outdated"` // there is another version to download
	Size        int64  `json:"size"`     // of the download in bytes
	Problem     string `json:"problem"`  // why the mod cannot be used, or empty

	Settings []mod.Setting  `json:"settings"`
	Presets  []mod.Preset   `json:"presets"`
	Values   map[string]any `json:"values"` // the changed ones
	Unfair   bool           `json:"unfair"` // changed values make races against others unfair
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
		active, err := l.modsByID(e, l.settings.Mods[e.Dir])
		if err != nil {
			return nil, err
		}
		g := Game{
			Dir:          e.Dir,
			ID:           e.ID,
			Name:         e.Name,
			Place:        place(e.Dir),
			Icon:         e.icon,
			Running:      e.running,
			Problems:     append([]string{}, e.problems...),
			OtherVersion: e.otherExe != "",
			Active:       []Mod{},
			Inactive:     []Mod{},
		}
		for _, m := range active {
			g.Active = append(g.Active, l.view(e, m))
		}
		for _, m := range all {
			if !slices.Contains(l.settings.Mods[e.Dir], m.ID) {
				g.Inactive = append(g.Inactive, l.view(e, m))
			}
		}
		for _, o := range l.catalog.Mods {
			if o.Game == e.ID && !slices.ContainsFunc(all, func(m mod.Mod) bool { return m.ID == o.Mod.ID }) {
				g.Inactive = append(g.Inactive, l.view(e, o.Mod))
			}
		}
		slices.SortStableFunc(g.Inactive, func(a, b Mod) int {
			return strings.Compare(strings.ToLower(a.Title), strings.ToLower(b.Title))
		})
		games = append(games, g)
	}
	return games, nil
}

// view returns a mod as the app shows it for a game. The caller holds the lock.
func (l *Library) view(e *entry, m mod.Mod) Mod {
	v := Mod{
		ID:          m.ID,
		Title:       m.Title,
		Description: m.Description,
		Author:      m.Author,
		Category:    m.Category,
		Icon:        m.Icon,
		Script:      m.Script,
		Readme:      m.Readme,
		Downloaded:  m.Dir != "",
		Official:    m.Dir == "" || filepath.Dir(m.Dir) == l.officialDir(e.ID),
		Problem:     m.Problem,
		Settings:    append([]mod.Setting{}, m.Config.Settings...),
		Presets:     append([]mod.Preset{}, m.Config.Presets...),
		Values:      l.values(e, m),
		Unfair:      m.Config.Unfair,
	}
	for i := range v.Settings {
		if v.Settings[i].Options == nil {
			v.Settings[i].Options = []mod.Option{}
		}
	}
	if o := l.catalog.find(e.ID, m.ID); o != nil && v.Official {
		v.Size = o.Size
		v.Outdated = v.Downloaded && l.settings.Versions[versionKey(e.ID, m.ID)] != o.Version
	}
	return v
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
