package ghosts

import (
	_ "embed"
	"encoding/json/v2"
	"fmt"
	"slices"

	"github.com/moorhuhn-os/restomod/internal/multiplayer"
)

// Some games have other laps in a time trial than in the online races. This file has them by ID of the game.
//
//go:embed trials.json
var trialsFile []byte

// A Game has the names of what a run can have. Clients send positions in these lists, starting at 1. Only laps are sent
// as their number.
type Game struct {
	ID      string
	Name    string
	Drivers []string
	Tracks  []string
	Classes []string
	Laps    []int

	defaultClass, defaultLaps int
}

// Games returns the games that have ghosts, by ID.
func Games() (map[string]*Game, error) {
	known, err := multiplayer.Games()
	if err != nil {
		return nil, err
	}
	var trials map[string]struct {
		Laps []int `json:"laps"`
	}
	if err := json.Unmarshal(trialsFile, &trials); err != nil {
		return nil, fmt.Errorf("read trials.json: %w", err)
	}
	games := make(map[string]*Game, len(known))
	for id, g := range known {
		game := &Game{ID: id, Name: g.Name, Drivers: g.Drivers, Tracks: g.Tracks, Classes: g.Classes, Laps: g.Laps,
			defaultClass: slices.Index(g.Classes, g.DefaultClass) + 1, defaultLaps: g.DefaultLaps}
		if trial, ok := trials[id]; ok {
			game.Laps = trial.Laps
		}
		if !slices.Contains(game.Laps, game.defaultLaps) {
			return nil, fmt.Errorf("read trials.json: %s does not have its default of %d laps", id, game.defaultLaps)
		}
		games[id] = game
	}
	return games, nil
}

func (g *Game) has(b Board) bool {
	return b.Track >= 1 && b.Track <= len(g.Tracks) && b.Class >= 1 && b.Class <= len(g.Classes) &&
		slices.Contains(g.Laps, b.Laps)
}
