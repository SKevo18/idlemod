package ghosts

import (
	"cmp"
	"encoding/json/v2"
	"io/fs"
	"maps"
	"slices"
	"time"
)

// A Flag says why a moderator does not trust a run. The file flags.jsonl has a line for each change, and the last one
// of a run counts.
type Flag struct {
	Run    int       `json:"run"`
	Reason string    `json:"reason"`          // empty to take the flag away
	Hidden bool      `json:"hidden,omitzero"` // the run is not on the leaderboard
	By     string    `json:"by"`
	Date   time.Time `json:"date"`
}

func (s *Store) readFlag(line []byte) error {
	f := &Flag{}
	err := json.Unmarshal(line, f)
	s.setFlag(f)
	return err
}

func (s *Store) setFlag(f *Flag) {
	if f.Reason == "" {
		delete(s.flags, f.Run)
	} else {
		s.flags[f.Run] = f
	}
}

func (s *Store) isHidden(r *Run) bool {
	f := s.flags[r.ID]
	return f != nil && f.Hidden
}

// SetFlag changes the flag of a run and sets its date.
func (s *Store) SetFlag(f Flag) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	r := s.runs[f.Run]
	if r == nil {
		return fs.ErrNotExist
	}
	f.Date = time.Now().UTC().Truncate(time.Second)
	if err := s.flagLog.add(f); err != nil {
		return err
	}
	s.setFlag(&f)
	// The best run of the player can be another one now.
	old := s.rankings[r.Board]
	s.rankings[r.Board] = &ranking{}
	for _, run := range slices.Concat(old.all, old.hidden) {
		s.rank(run)
	}
	return nil
}

// A Place is a run with its rank and its flag.
type Place struct {
	*Run
	Rank int   // starting at 1, or 0 for a run that is not in the list
	Flag *Flag // or nil
}

// Place returns a run with its rank among the best ones of all players, or false if there is no such run.
func (s *Store) Place(id int) (Place, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	r := s.runs[id]
	if r == nil {
		return Place{}, false
	}
	return s.place(r), true
}

func (s *Store) place(r *Run) Place {
	p := Place{Run: r, Flag: s.flags[r.ID]}
	if i, isBest := slices.BinarySearchFunc(s.rankings[r.Board].best, r, compareRuns); isBest {
		p.Rank = i + 1
	}
	return p
}

// Newest returns up to limit runs of all boards from a position on, the newest first, and the number of all of them. It
// can leave out the runs without a flag.
func (s *Store) Newest(onlyFlagged bool, from, limit int) ([]Place, int) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	runs := slices.SortedFunc(maps.Values(s.runs), func(a, b *Run) int { return cmp.Compare(b.ID, a.ID) })
	if onlyFlagged {
		runs = slices.DeleteFunc(runs, func(r *Run) bool { return s.flags[r.ID] == nil })
	}
	from = min(from, len(runs))
	var places []Place
	for _, r := range runs[from:min(from+limit, len(runs))] {
		places = append(places, s.place(r))
	}
	return places, len(runs)
}
