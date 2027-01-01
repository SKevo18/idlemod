package setup

import (
	"reflect"
	"strings"
	"testing"
)

func TestParse(t *testing.T) {
	long := strings.Repeat("ä", 100)
	got, err := Parse([]byte(`{"exe": "1\u202e2` + long + `", "mods": [{"id": "a", "title": "A\u0000\u202e\nB", "version": "12ab", "values": {"speed": "` + long + `"}},
		{"id": "b", "edited": true, "other": [1]}]}`))
	if err != nil {
		t.Fatal(err)
	}
	want := &Setup{"12" + strings.Repeat("ä", exeLetters-2), []Mod{
		{ID: "a", Title: "A B", Version: "12ab", Values: map[string]string{"speed": strings.Repeat("ä", maxLetters)}},
		{ID: "b", Edited: true},
	}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("Parse = %+v; want %+v", got, want)
	}
	if !got.Mods[0].IsOfficial() || got.Mods[1].IsOfficial() {
		t.Errorf("official = %t, %t; want only the first one", got.Mods[0].IsOfficial(), got.Mods[1].IsOfficial())
	}
	many := `{"mods": [` + strings.Repeat(`{"id": "a"},`, maxMods) + `{"id": "b"}]}`
	if got, err := Parse([]byte(many)); err != nil || len(got.Mods) != maxMods || got.Mods[maxMods-1].ID != "a" {
		t.Errorf("Parse of %d mods = %d, %v; want the first %d", maxMods+1, len(got.Mods), err, maxMods)
	}
	for _, bad := range []string{``, `[]`, `{"mods": [{}]}`, `{"mods": [{"id": "\u0000"}]}`, `{"mods": [{"id": "a", "values": {"b": 1}}]}`} {
		if got, err := Parse([]byte(bad)); err == nil {
			t.Errorf("Parse(%s) = %+v; want an error", bad, got)
		}
	}
}
