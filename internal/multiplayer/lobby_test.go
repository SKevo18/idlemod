package multiplayer

import (
	"encoding/json/v2"
	"slices"
	"testing"
	"time"
)

var testGame = &Game{ID: "test", Name: "Test", MaxPlayers: 4, Laps: []int{1, 3}, Classes: []string{"a", "b"},
	Drivers: []string{"x", "y"}, Tracks: []string{"1", "2", "3", "4", "5"}, DefaultLaps: 3, DefaultClass: "a"}

// A room is a lobby with a clock that only the test moves.
type room struct {
	*lobby
	now  time.Time
	sent map[*player][]map[string]any
}

func newRoom(t *testing.T, code string, players int) *room {
	t.Helper()
	start := time.Now()
	rules := DefaultRules
	r := &room{now: start, sent: map[*player][]map[string]any{}}
	r.lobby = newLobby(testGame, &rules, func(at time.Time) float64 { return at.Sub(start).Seconds() * 1000 }, code)
	for i := range players {
		r.join(i + 1)
	}
	return r
}

func (r *room) join(id int) *player {
	p := &player{id: id, name: string(rune('A' + id - 1)), driver: 1}
	p.send = func(frame []byte) {
		var message map[string]any
		if err := json.Unmarshal(frame[2:], &message); err != nil {
			panic(err)
		}
		r.sent[p] = append(r.sent[p], message)
	}
	r.add(p)
	return p
}

func (r *room) pass(d time.Duration) {
	r.now = r.now.Add(d)
	r.step(r.now)
}

func (r *room) expect(t *testing.T, want phase) {
	t.Helper()
	if r.phase != want {
		t.Fatalf("phase = %s, want %s", r.phase, want)
	}
}

// runRace goes from the vote to the results and returns the track.
func (r *room) runRace(t *testing.T) int {
	t.Helper()
	r.expect(t, phaseVoting)
	r.pass(r.ends.Sub(r.now))
	r.expect(t, phaseLoading)
	number, track := r.race.number, r.race.track
	for _, p := range r.players {
		r.ready(p, number)
	}
	r.pass(0)
	r.expect(t, phaseRacing)
	r.pass(time.Minute)
	for i, p := range r.players {
		r.finish(p, number, 50+float64(i), r.now)
	}
	r.pass(0)
	r.expect(t, phaseResults)
	return track
}

func TestVote(t *testing.T) {
	tests := []struct {
		name  string
		votes []int
		want  []int // possible winners
	}{
		{"majority", []int{2, 2, 4}, []int{2}},
		{"draw", []int{2, 2, 4, 4}, []int{2, 4}},
		{"nobody", []int{0, 0, 0}, []int{1, 2, 3, 4, 5}},
		{"not a track", []int{9, -1, 0, 3}, []int{3}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			seen := map[int]bool{}
			for range 300 {
				r := newRoom(t, "", len(test.votes))
				r.pass(0)
				r.expect(t, phaseVoting)
				for i, track := range test.votes {
					r.castVote(r.players[i], track)
				}
				r.pass(DefaultRules.Vote - time.Millisecond)
				r.expect(t, phaseVoting)
				r.pass(time.Millisecond)
				r.expect(t, phaseLoading)
				seen[r.race.track] = true
			}
			for track := range seen {
				if !slices.Contains(test.want, track) {
					t.Errorf("track %d won, want one of %v", track, test.want)
				}
			}
			if len(seen) != len(test.want) {
				t.Errorf("winners = %v, want all of %v", seen, test.want)
			}
		})
	}
}

func TestRandomTracksDoNotRepeatInACycle(t *testing.T) {
	r := newRoom(t, "CODE2", 2)
	r.configure(r.players[0], Settings{Pick: pickRandom, Laps: 1, Class: 1})
	last := 0
	for cycle := range 50 {
		seen := map[int]bool{}
		for range testGame.Tracks {
			r.start(r.players[0], r.now)
			announced := r.next
			track := r.runRace(t)
			if track != announced {
				t.Fatalf("track = %d, but %d was announced", track, announced)
			}
			if seen[track] || track == last {
				t.Fatalf("cycle %d: track %d came again too early", cycle, track)
			}
			seen[track], last = true, track
			r.pass(DefaultRules.Results)
			r.expect(t, phaseWaiting)
		}
	}
}

func TestPublicLobbyGoesOn(t *testing.T) {
	r := newRoom(t, "", 1)
	r.pass(time.Hour)
	r.expect(t, phaseWaiting)
	r.join(2)
	r.pass(0)
	r.runRace(t)
	if r.players[0].wins != 1 || r.players[1].wins != 0 {
		t.Errorf("wins = %d and %d, want 1 and 0", r.players[0].wins, r.players[1].wins)
	}
	r.pass(DefaultRules.Results)
	r.runRace(t)
	r.pass(DefaultRules.Results)
	r.remove(r.players[1])
	r.pass(0)
	r.expect(t, phaseWaiting)
}

func TestPrivateRoomBelongsToOwner(t *testing.T) {
	r := newRoom(t, "CODE2", 2)
	owner, guest := r.players[0], r.players[1]
	if r.settings.Laps != 2 || r.settings.Class != 1 {
		t.Errorf("settings = %+v, want the defaults of the game", r.settings)
	}
	r.start(guest, r.now)
	r.configure(guest, Settings{Pick: pickRandom, Laps: 2, Class: 2})
	r.pass(time.Hour)
	r.expect(t, phaseWaiting)
	if r.settings.Pick != pickVote {
		t.Error("a guest changed the settings")
	}
	r.remove(owner)
	r.configure(guest, Settings{Pick: pickRandom, Laps: 3, Class: 1})
	if r.settings.Pick != pickVote {
		t.Error("the settings took a number of laps that does not exist")
	}
	r.start(guest, r.now)
	r.expect(t, phaseVoting)
}

func TestWinnerDoesNotHaveToWait(t *testing.T) {
	for _, leavesLobby := range []bool{false, true} {
		r := newRoom(t, "", 3)
		r.pass(0)
		r.pass(DefaultRules.Vote)
		winner, others := r.players[0], slices.Clone(r.players[1:])
		for _, p := range r.players {
			r.ready(p, r.race.number)
		}
		r.pass(0)
		r.pass(time.Minute)
		r.finish(winner, r.race.number, 50, r.now)
		r.finish(others[0], r.race.number, 55, r.now)
		want := 1
		if leavesLobby {
			r.remove(winner)
			want = 0
		} else {
			r.quit(winner)
		}
		r.pass(0)
		r.pass(DefaultRules.AfterFirst)
		r.expect(t, phaseResults)
		if winner.wins != want || others[0].wins != 0 || others[1].wins != 0 {
			t.Errorf("leaves lobby %v: wins = %d, %d and %d, want %d, 0 and 0", leavesLobby, winner.wins, others[0].wins,
				others[1].wins, want)
		}
	}
}

func TestLongRaceWaitsLonger(t *testing.T) {
	r := newRoom(t, "", 2)
	r.pass(0)
	r.pass(DefaultRules.Vote)
	for _, p := range r.players {
		r.ready(p, r.race.number)
	}
	r.pass(0)
	r.pass(DefaultRules.GoDelay + 6*time.Minute)
	r.finish(r.players[0], r.race.number, 360, r.now)
	r.pass(0)
	r.pass(2*time.Minute - time.Second)
	r.expect(t, phaseRacing)
	r.pass(time.Second)
	r.expect(t, phaseResults)
}

func TestSlowAndLostPlayers(t *testing.T) {
	r := newRoom(t, "", 4)
	r.pass(0)
	r.pass(DefaultRules.Vote)
	number := r.race.number
	first, second, third, slow := r.players[0], r.players[1], r.players[2], r.players[3]
	late := first // somebody can only join when a place is free
	for _, p := range []*player{first, second, third} {
		r.ready(p, number)
	}
	r.pass(DefaultRules.Load - time.Millisecond)
	r.expect(t, phaseLoading)
	r.pass(time.Millisecond)
	r.expect(t, phaseRacing)
	if r.slotOf(slow, number) >= 0 {
		t.Error("a player who did not load is still in the race")
	}

	r.pass(time.Minute)
	r.finish(second, number+1, 10, r.now) // from another race
	r.finish(second, number, 0, r.now)
	r.finish(second, number, 40, r.now)
	r.finish(second, number, 1, r.now) // only the first one counts
	r.remove(late)
	r.pass(0)
	r.expect(t, phaseRacing)
	r.pass(DefaultRules.AfterFirst)
	r.expect(t, phaseResults)
	if len(r.results) != 4 || r.results[0] != (raceResult{"B", 40}) || r.results[1].Time != 0 {
		t.Errorf("results = %v, want B with 40 s and 3 without a time", r.results)
	}
	if r.owner == late {
		t.Error("the owner is not in the lobby")
	}
}
