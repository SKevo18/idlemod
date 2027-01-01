// Package setup describes the game in which somebody drove a time trial. The app writes it for each start, and the
// server of the leaderboards keeps it with a run, so that moderators can see what could have helped the driver.
package setup

import (
	"encoding/json/v2"
	"errors"
	"slices"

	"github.com/moorhuhn-os/restomod/internal/cleantext"
)

// MaxSize is how many bytes a setup can have as JSON.
const MaxSize = 64 << 10

const (
	maxMods    = 100
	maxLetters = 60 // of each text
	exeLetters = 64 // of a SHA-256
)

// A Setup has the active mods in their order. It comes from the computer of the player, so all of it can be wrong.
type Setup struct {
	Exe  string `json:"exe,omitempty"` // SHA-256 of the exe, or empty for the version that the mods are made for
	Mods []Mod  `json:"mods"`
}

// A Mod is an active mod.
type Mod struct {
	ID      string            `json:"id"`
	Title   string            `json:"title"`
	Version string            `json:"version,omitempty"` // empty for a mod that is not from the app's own list
	Edited  bool              `json:"edited,omitzero"`   // its files changed after the download
	Values  map[string]string `json:"values,omitempty"`  // the settings that the player changed
}

// New returns a setup. It cuts long lists and texts and leaves out letters that cannot be shown.
func New(exe string, mods []Mod) *Setup {
	mods = mods[:min(len(mods), maxMods)]
	s := &Setup{Exe: cleantext.Line(exe, exeLetters), Mods: make([]Mod, len(mods))}
	for i, m := range mods {
		clean := Mod{ID: line(m.ID), Title: line(m.Title), Version: line(m.Version), Edited: m.Edited}
		if len(m.Values) > 0 {
			clean.Values = make(map[string]string, len(m.Values))
		}
		for name, value := range m.Values {
			clean.Values[line(name)] = line(value)
		}
		s.Mods[i] = clean
	}
	return s
}

func line(text string) string { return cleantext.Line(text, maxLetters) }

// Parse reads the JSON of a client and cleans it like New.
func Parse(data []byte) (*Setup, error) {
	var raw Setup
	if err := json.Unmarshal(data, &raw); err != nil {
		return nil, err
	}
	s := New(raw.Exe, raw.Mods)
	if slices.ContainsFunc(s.Mods, func(m Mod) bool { return m.ID == "" }) {
		return nil, errors.New("a mod has no ID")
	}
	return s, nil
}

// IsOfficial tells whether the mod is as the app offers it.
func (m Mod) IsOfficial() bool { return m.Version != "" && !m.Edited }
