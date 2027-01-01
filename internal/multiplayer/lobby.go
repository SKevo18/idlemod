package multiplayer

import (
	"cmp"
	"math"
	"math/rand/v2"
	"slices"
	"time"
)

type phase string

const (
	phaseWaiting phase = "waiting" // for more players, or for the owner of a private room
	phaseVoting  phase = "voting"  // or, with random tracks, a short time that shows the next one
	phaseLoading phase = "loading"
	phaseRacing  phase = "racing"
	phaseResults phase = "results"
)

const (
	pickVote   = "vote"
	pickRandom = "random"
)

// Settings are what the owner of a private room can choose. Laps and Class are positions in the lists of the game.
type Settings struct {
	Pick  string `json:"pick"`
	Laps  int    `json:"laps"`
	Class int    `json:"class"`
}

// Rules are the times and limits of all lobbies.
type Rules struct {
	Vote       time.Duration
	Preview    time.Duration // instead of the vote when tracks are random
	Load       time.Duration // who is not ready then does not take part
	GoDelay    time.Duration // so that the start signal reaches everybody before it counts
	AfterFirst time.Duration // from the first finish to the end of the race, or a third of the winner's time if that is longer
	Race       time.Duration // the longest race
	Results    time.Duration
	MinPlayers int    // in a public lobby
	PublicPick string // vote or random
}

// DefaultRules are the rules of the public server.
var DefaultRules = Rules{
	Vote:       10 * time.Second,
	Preview:    5 * time.Second,
	Load:       90 * time.Second,
	GoDelay:    time.Second,
	AfterFirst: 60 * time.Second,
	Race:       20 * time.Minute,
	Results:    8 * time.Second,
	MinPlayers: 2,
	PublicPick: pickVote,
}

// A player is one connection. The server's lock protects the fields, and the lobby only uses the ones here.
type player struct {
	id     int
	name   string
	driver int
	wins   int
	send   func(frame []byte)
	client *client

	lobby *lobby
	vote  int
}

type slot struct {
	player *player // nil after leaving
	id     int     // of the player, also after leaving
	name   string
	ready  bool
	time   float64 // 0 before the finish
}

type race struct {
	number      uint16
	track       int
	slots       []slot
	started     time.Time
	firstFinish time.Time
}

// A lobby is a group of players that race again and again. It has no goroutine and no timer of its own, because the
// server calls step often.
type lobby struct {
	game     *Game
	rules    *Rules
	clock    func(time.Time) float64 // the clock that clients know
	code     string                  // empty for a public lobby
	owner    *player
	players  []*player
	settings Settings
	phase    phase
	ends     time.Time
	next     int   // the random track that comes next, or 0
	bag      []int // tracks that this cycle has left
	last     int   // the last track
	race     *race
	races    uint16
	results  []raceResult
	changed  bool // the players have to hear about it
}

func newLobby(game *Game, rules *Rules, clock func(time.Time) float64, code string) *lobby {
	pick := pickVote
	if code == "" {
		pick = rules.PublicPick
	}
	return &lobby{game: game, rules: rules, clock: clock, code: code, phase: phaseWaiting,
		settings: Settings{Pick: pick, Laps: slices.Index(game.Laps, game.DefaultLaps) + 1,
			Class: slices.Index(game.Classes, game.DefaultClass) + 1}}
}

func (l *lobby) isFull() bool { return len(l.players) >= l.game.MaxPlayers }

func (l *lobby) add(p *player) {
	l.players = append(l.players, p)
	p.lobby, p.vote, p.wins = l, 0, 0
	if l.owner == nil {
		l.owner = p
	}
	l.changed = true
}

func (l *lobby) remove(p *player) {
	l.quit(p)
	l.players = slices.DeleteFunc(l.players, func(other *player) bool { return other == p })
	p.lobby = nil
	if l.owner == p {
		l.owner = nil
		if len(l.players) > 0 {
			l.owner = l.players[0]
		}
	}
	l.changed = true
}

// slotOf returns the position of a player in a race, or -1. Messages can be late and belong to an earlier race.
func (l *lobby) slotOf(p *player, number uint16) int {
	if l.race == nil || l.race.number != number {
		return -1
	}
	return slices.IndexFunc(l.race.slots, func(s slot) bool { return s.player == p })
}

func (l *lobby) configure(p *player, s Settings) {
	if l.code == "" || p != l.owner || (s.Pick != pickVote && s.Pick != pickRandom) ||
		s.Laps < 1 || s.Laps > len(l.game.Laps) || s.Class < 1 || s.Class > len(l.game.Classes) {
		return
	}
	l.settings = s
	l.changed = true
}

// start begins the next race of a private room.
func (l *lobby) start(p *player, now time.Time) {
	if l.code != "" && p == l.owner && l.phase == phaseWaiting {
		l.choose(now)
	}
}

func (l *lobby) castVote(p *player, track int) {
	if l.phase == phaseVoting && l.next == 0 && track >= 1 && track <= len(l.game.Tracks) {
		p.vote = track
		l.changed = true
	}
}

func (l *lobby) ready(p *player, number uint16) {
	if i := l.slotOf(p, number); i >= 0 {
		l.race.slots[i].ready = true
	}
}

func (l *lobby) finish(p *player, number uint16, seconds float64, now time.Time) {
	i := l.slotOf(p, number)
	if i < 0 || l.phase != phaseRacing || l.race.slots[i].time != 0 || !(seconds > 0 && seconds < math.MaxInt32) {
		return
	}
	l.race.slots[i].time = seconds
	if l.race.firstFinish.IsZero() {
		l.race.firstFinish = now
	}
	l.broadcast(slotMessage{"finished", number, i + 1, seconds})
}

// quit takes a player out of the race, but not out of the lobby.
func (l *lobby) quit(p *player) {
	if l.race == nil {
		return
	}
	i := l.slotOf(p, l.race.number)
	if i < 0 {
		return
	}
	l.race.slots[i].player = nil
	l.broadcast(slotMessage{"gone", l.race.number, i + 1, 0})
	l.changed = true
}

// step moves the lobby on when a phase is over, and tells the players about changes.
func (l *lobby) step(now time.Time) {
	enough := l.code != "" || len(l.players) >= l.rules.MinPlayers
	switch l.phase {
	case phaseWaiting:
		if l.code == "" && enough {
			l.choose(now)
		}
	case phaseVoting:
		if !enough {
			l.enter(phaseWaiting, time.Time{})
		} else if !now.Before(l.ends) {
			l.load(l.pick(), now)
		}
	case phaseLoading:
		if !now.Before(l.ends) {
			for _, s := range l.race.slots {
				if s.player != nil && !s.ready {
					l.quit(s.player)
				}
			}
		}
		if l.allSlots(func(s slot) bool { return s.ready }) {
			at := now.Add(l.rules.GoDelay)
			l.race.started = at
			l.broadcast(goMessage{"go", l.race.number, l.clock(at)})
			l.enter(phaseRacing, time.Time{})
		}
	case phaseRacing:
		first := l.race.firstFinish
		if l.ends.IsZero() && !first.IsZero() {
			l.enter(phaseRacing, first.Add(max(l.rules.AfterFirst, first.Sub(l.race.started)/3)))
		}
		if l.allSlots(func(s slot) bool { return s.time != 0 }) || !now.Before(l.race.started.Add(l.rules.Race)) ||
			(!l.ends.IsZero() && !now.Before(l.ends)) {
			l.finishRace(now)
		}
	case phaseResults:
		if now.Before(l.ends) {
			break
		}
		if l.code == "" && enough {
			l.choose(now)
		} else {
			l.enter(phaseWaiting, time.Time{})
		}
	}
	if l.changed {
		l.changed = false
		l.broadcast(l.message())
	}
}

func (l *lobby) enter(p phase, ends time.Time) {
	l.phase, l.ends, l.changed = p, ends, true
}

// allSlots reports whether something holds for everybody who is still in the race. It is true for an empty race.
func (l *lobby) allSlots(holds func(slot) bool) bool {
	return !slices.ContainsFunc(l.race.slots, func(s slot) bool { return s.player != nil && !holds(s) })
}

// choose opens the vote, or shows the random track that comes next.
func (l *lobby) choose(now time.Time) {
	for _, p := range l.players {
		p.vote = 0
	}
	l.next = 0
	if l.settings.Pick == pickRandom {
		l.next = l.draw()
		l.enter(phaseVoting, now.Add(l.rules.Preview))
		return
	}
	l.enter(phaseVoting, now.Add(l.rules.Vote))
}

// draw takes a random track that did not come up in this cycle. A new cycle does not start with the last track.
func (l *lobby) draw() int {
	if len(l.bag) == 0 {
		l.bag = rand.Perm(len(l.game.Tracks))
		if end := len(l.bag) - 1; end > 0 && l.bag[end]+1 == l.last {
			other := rand.IntN(end)
			l.bag[end], l.bag[other] = l.bag[other], l.bag[end]
		}
	}
	track := l.bag[len(l.bag)-1] + 1
	l.bag = l.bag[:len(l.bag)-1]
	return track
}

func (l *lobby) votes() []int {
	votes := make([]int, len(l.game.Tracks))
	for _, p := range l.players {
		if p.vote > 0 {
			votes[p.vote-1]++
		}
	}
	return votes
}

// pick returns the track with the most votes. Chance decides a draw, and also a vote without votes.
func (l *lobby) pick() int {
	if l.next != 0 {
		return l.next
	}
	votes := l.votes()
	most := slices.Max(votes)
	if most == 0 {
		return 1 + rand.IntN(len(votes))
	}
	var best []int
	for i, count := range votes {
		if count == most {
			best = append(best, i+1)
		}
	}
	return best[rand.IntN(len(best))]
}

func (l *lobby) load(track int, now time.Time) {
	l.races++
	l.race = &race{number: l.races, track: track}
	l.last, l.next, l.results = track, 0, nil
	message := raceMessage{Type: "race", Race: l.races, Track: track, Laps: l.settings.Laps, Class: l.settings.Class,
		Seed: rand.Uint32()}
	for _, i := range rand.Perm(len(l.players)) {
		p := l.players[i]
		l.race.slots = append(l.race.slots, slot{player: p, id: p.id, name: p.name})
		message.Slots = append(message.Slots, slotInfo{p.id, p.name, p.driver})
	}
	l.broadcast(message)
	l.enter(phaseLoading, now.Add(l.rules.Load))
}

func (l *lobby) finishRace(now time.Time) {
	slices.SortStableFunc(l.race.slots, func(a, b slot) int {
		if (a.time == 0) != (b.time == 0) {
			return cmp.Compare(b.time, a.time) // 0 is no finish and comes last
		}
		return cmp.Compare(a.time, b.time)
	})
	for _, s := range l.race.slots {
		l.results = append(l.results, raceResult{s.name, s.time})
	}
	if first := l.race.slots[0]; first.time != 0 && len(l.race.slots) > 1 {
		for _, p := range l.players {
			if p.id == first.id { // the winner may have left the race after the finish
				p.wins++
			}
		}
	}
	l.broadcast(endMessage{"end", l.race.number})
	l.race = nil
	l.enter(phaseResults, now.Add(l.rules.Results))
}

func (l *lobby) message() lobbyMessage {
	m := lobbyMessage{Type: "lobby", Code: l.code, Owner: l.owner.id, Phase: l.phase, Settings: l.settings,
		Next: l.next, Votes: l.votes(), MinPlayers: l.rules.MinPlayers, Results: l.results}
	if !l.ends.IsZero() {
		m.Ends = l.clock(l.ends)
	}
	for _, p := range l.players {
		racing := l.race != nil && l.slotOf(p, l.race.number) >= 0
		m.Players = append(m.Players, playerInfo{p.id, p.name, p.driver, p.wins, racing})
	}
	return m
}

func (l *lobby) broadcast(message any) {
	if len(l.players) == 0 {
		return
	}
	frame := encode(message)
	for _, p := range l.players {
		p.send(frame)
	}
}
