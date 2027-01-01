package mod

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
)

// A Config has the settings of a mod, from its config.json. The defaults are the values of the game, so a mod without
// changed values changes nothing.
type Config struct {
	Unfair   bool      `json:"unfair"` // changed values make races against others unfair
	Settings []Setting `json:"settings"`
	Presets  []Preset  `json:"presets"`
}

// A Setting is a value that the user can change. It is a switch if the default is a bool, and a choice if the default
// is a string. Otherwise it is a number.
type Setting struct {
	ID      string   `json:"id"`
	Name    string   `json:"name"`
	Group   string   `json:"group"` // the heading over the setting, or empty
	Hint    string   `json:"hint"`  // explains the setting, or empty
	Default any      `json:"default"`
	Min     float64  `json:"min"`
	Max     float64  `json:"max"`
	Step    float64  `json:"step"`
	Unit    string   `json:"unit"`
	Options []Option `json:"options"`
}

// An Option is one of the values of a choice.
type Option struct {
	Value string `json:"value"`
	Name  string `json:"name"`
}

// A Preset changes several settings at once. The others get their defaults.
type Preset struct {
	Name   string         `json:"name"`
	Values map[string]any `json:"values"`
}

var settingID = regexp.MustCompile(`^[a-z][a-z0-9_]*$`)

func readConfig(dir string) (Config, error) {
	var c Config
	data, err := os.ReadFile(filepath.Join(dir, configFile))
	if errors.Is(err, fs.ErrNotExist) {
		return c, nil
	}
	if err == nil {
		err = json.Unmarshal(data, &c)
	}
	if err == nil {
		err = c.check()
	}
	if err != nil {
		return Config{}, fmt.Errorf("%s: %w", configFile, err)
	}
	return c, nil
}

func (c Config) check() error {
	seen := map[string]bool{}
	for _, s := range c.Settings {
		if !settingID.MatchString(s.ID) || seen[s.ID] {
			return fmt.Errorf("%q cannot be the ID of a setting", s.ID)
		}
		seen[s.ID] = true
		if _, ok := s.Default.(float64); ok && (s.Min >= s.Max || s.Step <= 0) {
			return fmt.Errorf("%s needs min, max and step", s.ID)
		}
		if v, ok := s.accept(s.Default); !ok || v != s.Default {
			return fmt.Errorf("the default of %s is not one of its values", s.ID)
		}
	}
	for _, p := range c.Presets {
		for id, value := range p.Values {
			i := slices.IndexFunc(c.Settings, func(s Setting) bool { return s.ID == id })
			if i < 0 {
				return fmt.Errorf("the preset %s has the unknown setting %s", p.Name, id)
			}
			if v, ok := c.Settings[i].accept(value); !ok || v != value {
				return fmt.Errorf("the preset %s has a value for %s that is not allowed", p.Name, id)
			}
		}
	}
	return nil
}

// accept moves a number between the limits. It returns false for a value of another kind and for an unknown option.
func (s Setting) accept(value any) (any, bool) {
	switch s.Default.(type) {
	case bool:
		_, ok := value.(bool)
		return value, ok
	case string:
		return value, slices.ContainsFunc(s.Options, func(o Option) bool { return o.Value == value })
	case float64:
		number, ok := value.(float64)
		return min(max(number, s.Min), s.Max), ok
	}
	return nil, false
}

// Changed returns the values that are not the defaults. Another version of the mod can have other settings, so it
// leaves out what this one does not know.
func (c Config) Changed(values map[string]any) map[string]any {
	changed := map[string]any{}
	for _, s := range c.Settings {
		if v, ok := s.accept(values[s.ID]); ok && v != s.Default {
			changed[s.ID] = v
		}
	}
	return changed
}

// all returns a value for each setting, as the template of the patches gets them.
func (c Config) all(changed map[string]any) map[string]any {
	values := map[string]any{}
	for _, s := range c.Settings {
		value, ok := changed[s.ID]
		if !ok {
			value = s.Default
		}
		if n, ok := value.(float64); ok {
			value = number(n)
		}
		values[s.ID] = value
	}
	return values
}
