package multiplayer

import (
	"embed"
	"encoding/json/v2"
	"fmt"
	"io/fs"
	"path"
	"slices"
	"strings"
)

//go:embed games/*.json
var gameFiles embed.FS

// A Game is what the server knows about a game. Clients send and get positions in these lists, starting at 1.
type Game struct {
	ID         string   `json:"id"`
	Name       string   `json:"name"`
	MaxPlayers int      `json:"max_players"`
	Laps       []int    `json:"laps"`
	Classes    []string `json:"classes"`
	Drivers    []string `json:"drivers"`
	Tracks     []string `json:"tracks"`

	// Public lobbies use these, and private rooms start with them.
	DefaultLaps  int    `json:"default_laps"`
	DefaultClass string `json:"default_class"`
}

// Games reads the games that come with the server, by ID.
func Games() (map[string]*Game, error) {
	files, err := fs.Glob(gameFiles, "games/*.json")
	if err != nil {
		return nil, err
	}
	games := make(map[string]*Game, len(files))
	for _, name := range files {
		content, err := fs.ReadFile(gameFiles, name)
		if err != nil {
			return nil, err
		}
		g := &Game{ID: strings.TrimSuffix(path.Base(name), ".json")}
		if err := json.Unmarshal(content, g); err != nil {
			return nil, fmt.Errorf("read %s: %w", name, err)
		}
		if g.MaxPlayers < 2 || len(g.Laps) == 0 || len(g.Classes) == 0 || len(g.Drivers) == 0 || len(g.Tracks) == 0 {
			return nil, fmt.Errorf("read %s: a list is empty or max_players is below 2", name)
		}
		if !slices.Contains(g.Laps, g.DefaultLaps) || !slices.Contains(g.Classes, g.DefaultClass) {
			return nil, fmt.Errorf("read %s: default_laps or default_class is not in its list", name)
		}
		games[g.ID] = g
	}
	return games, nil
}
