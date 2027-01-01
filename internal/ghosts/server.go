// Package ghosts is the server for the leaderboards of time trials. Players submit their runs with a recording, and
// others can download it to race against it. The server only stores the recordings and does not know what is in them.
package ghosts

import (
	"cmp"
	"embed"
	"encoding/json/v2"
	"errors"
	"fmt"
	"html/template"
	"io"
	"io/fs"
	"log/slog"
	"maps"
	"net/http"
	"net/netip"
	"net/url"
	"slices"
	"strconv"
	"sync"
	"time"

	"github.com/SKevo18/restomod/internal/multiplayer"
)

const (
	maxRecording  = 512 << 10
	minTime       = 5_000     // milliseconds
	maxTime       = 3_600_000 // milliseconds
	maxPage       = 100
	pageRows      = 50  // of the web page
	maxPerHour    = 120 // submitted runs of one address
	limitInterval = time.Hour
)

//go:embed pages/*.html
var pageFiles embed.FS

var pages = template.Must(template.New("").Funcs(template.FuncMap{"clock": clock}).ParseFS(pageFiles, "pages/*.html"))

func clock(milliseconds int) string {
	return fmt.Sprintf("%d:%02d.%02d", milliseconds/60000, milliseconds/1000%60, milliseconds/10%100)
}

// A Server answers the mods and shows the leaderboards as web pages.
type Server struct {
	games    map[string]*Game
	store    *Store
	ipHeader string

	mu        sync.Mutex
	submitted map[string]int // runs by address since limitStart
	limitFrom time.Time
}

// NewServer returns a server for some games. ipHeader is the header in which a reverse proxy gives the address of the
// player. It is empty if there is no proxy, because then anybody could send it.
func NewServer(games map[string]*Game, store *Store, ipHeader string) *Server {
	return &Server{games: games, store: store, ipHeader: ipHeader, submitted: map[string]int{}}
}

// Handler returns the pages and the API:
//
//	GET  /api/runs?game=mhk_2&track=1&class=1&laps=3&all=1&from=0&limit=50
//	     a part of a leaderboard, with all=1 all runs and otherwise only the best one of each player
//	POST /api/runs?game=mhk_2&track=1&class=1&laps=3&driver=1&name=A&time=73500
//	     submits a run, the body is the recording and the time is in milliseconds
//	GET  /api/runs/{id}
//	     the recording
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", s.showGames)
	mux.HandleFunc("GET /{game}", s.showBoard)
	mux.HandleFunc("GET /api/runs", s.list)
	mux.HandleFunc("POST /api/runs", s.submit)
	mux.HandleFunc("GET /api/runs/{id}", s.download)
	return mux
}

// A problem is an answer that says what was wrong with a request.
type problem struct {
	status int
	code   string // the mod knows a text for each one
}

func (p problem) Error() string { return p.code }

var (
	errGame      = problem{http.StatusNotFound, "game"}
	errBoard     = problem{http.StatusBadRequest, "board"}
	errRun       = problem{http.StatusBadRequest, "run"}
	errTooLarge  = problem{http.StatusRequestEntityTooLarge, "large"}
	errTooMany   = problem{http.StatusTooManyRequests, "many"}
	errNoSpace   = problem{http.StatusInsufficientStorage, "space"}
	errNoRun     = problem{http.StatusNotFound, "missing"}
	errServer    = problem{http.StatusInternalServerError, "server"}
	errorMessage = map[string]string{"game": "There is no such game.", "board": "There is no such track, class or number of laps."}
)

func answer(w http.ResponseWriter, status int, value any) {
	body, err := json.Marshal(value)
	if err != nil {
		slog.Error("cannot write an answer", "error", err)
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	w.Write(body)
}

func refuse(w http.ResponseWriter, err error) {
	p, ok := errors.AsType[problem](err)
	if !ok {
		slog.Error("cannot answer a request", "error", err)
		p = errServer
	}
	answer(w, p.status, map[string]string{"error": p.code})
}

// number reads a number of a request. Anything else gives 0, which no list has.
func number(query url.Values, name string) int {
	n, _ := strconv.Atoi(query.Get(name))
	return n
}

func (s *Server) board(query url.Values) (*Game, Board, error) {
	g := s.games[query.Get("game")]
	if g == nil {
		return nil, Board{}, errGame
	}
	b := Board{g.ID, number(query, "track"), number(query, "class"), number(query, "laps")}
	if !g.has(b) {
		return nil, Board{}, errBoard
	}
	return g, b, nil
}

// An entry is a run as clients see it.
type entry struct {
	ID      int    `json:"id"`
	Rank    int    `json:"rank"`
	Name    string `json:"name"`
	Time    int    `json:"time"`
	Driver  int    `json:"driver"`
	Address string `json:"address"`
	Date    string `json:"date"`
}

func entries(runs []*Run, from int) []entry {
	list := make([]entry, len(runs))
	for i, r := range runs {
		list[i] = entry{r.ID, from + i + 1, r.Name, r.Time, r.Driver, r.ShortAddress(), r.Date.Format(time.DateOnly)}
	}
	return list
}

func (s *Server) list(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	_, b, err := s.board(query)
	if err != nil {
		refuse(w, err)
		return
	}
	from, limit := max(number(query, "from"), 0), number(query, "limit")
	if limit < 1 || limit > maxPage {
		limit = maxPage
	}
	runs, total := s.store.Page(b, query.Get("all") == "1", from, limit)
	answer(w, http.StatusOK, struct {
		Total int     `json:"total"`
		From  int     `json:"from"`
		Runs  []entry `json:"runs"`
	}{total, from, entries(runs, from)})
}

func (s *Server) addressOf(r *http.Request) (netip.Addr, error) {
	if s.ipHeader != "" {
		return netip.ParseAddr(r.Header.Get(s.ipHeader))
	}
	at, err := netip.ParseAddrPort(r.RemoteAddr)
	return at.Addr(), err
}

// allow counts a run of an address and reports whether it keeps the limit.
func (s *Server) allow(address string, now time.Time) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if now.Sub(s.limitFrom) >= limitInterval {
		s.limitFrom = now
		clear(s.submitted)
	}
	s.submitted[address]++
	return s.submitted[address] <= maxPerHour
}

func (s *Server) submit(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	g, b, err := s.board(query)
	if err != nil {
		refuse(w, err)
		return
	}
	driver, milliseconds := number(query, "driver"), number(query, "time")
	name := multiplayer.CleanName(query.Get("name"))
	if driver < 1 || driver > len(g.Drivers) || milliseconds < minTime || milliseconds > maxTime || name == "" {
		refuse(w, errRun)
		return
	}
	address, err := s.addressOf(r)
	if err != nil {
		refuse(w, fmt.Errorf("read the address of a player: %w", err))
		return
	}
	hash := s.store.HashAddress(address)
	if !s.allow(hash, time.Now()) {
		refuse(w, errTooMany)
		return
	}
	recording, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxRecording))
	if _, isTooLarge := errors.AsType[*http.MaxBytesError](err); isTooLarge {
		refuse(w, errTooLarge)
		return
	}
	if err != nil || len(recording) == 0 {
		refuse(w, errRun)
		return
	}
	run, err := s.store.Add(Run{Board: b, Driver: driver, Name: name, Time: milliseconds, Address: hash}, recording)
	if errors.Is(err, errFull) {
		slog.Warn("no space for a run")
		err = errNoSpace
	}
	if err != nil {
		refuse(w, err)
		return
	}
	slog.Info("run submitted", "game", g.ID, "id", run.ID, "address", run.ShortAddress())
	answer(w, http.StatusCreated, map[string]int{"id": run.ID, "rank": s.store.Rank(run, false)})
}

func (s *Server) download(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.Atoi(r.PathValue("id"))
	if err != nil {
		refuse(w, errNoRun)
		return
	}
	recording, err := s.store.Recording(id)
	if errors.Is(err, fs.ErrNotExist) {
		err = errNoRun
	}
	if err != nil {
		refuse(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
	w.Write(recording)
}

func show(w http.ResponseWriter, status int, page string, data any) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	if err := pages.ExecuteTemplate(w, page, data); err != nil {
		slog.Error("cannot show a page", "page", page, "error", err)
	}
}

func (s *Server) sortedGames() []*Game {
	return slices.SortedFunc(maps.Values(s.games), func(a, b *Game) int { return cmp.Compare(a.Name, b.Name) })
}

func (s *Server) showGames(w http.ResponseWriter, _ *http.Request) {
	type row struct {
		*Game
		Runs int
	}
	var rows []row
	for _, g := range s.sortedGames() {
		rows = append(rows, row{g, s.store.Count(func(b Board) bool { return b.Game == g.ID })})
	}
	show(w, http.StatusOK, "games.html", rows)
}

// A choice is a link to the same page with another track, class, number of laps or list.
type choice struct {
	Name     string
	Link     string
	IsChosen bool
	Runs     int
}

// A view is what the page of a game shows.
type view struct {
	Board
	all  bool
	page int
}

func (v view) link() string {
	values := url.Values{"track": {strconv.Itoa(v.Track)}, "class": {strconv.Itoa(v.Class)}, "laps": {strconv.Itoa(v.Laps)}}
	if v.all {
		values.Set("all", "1")
	}
	if v.page > 1 {
		values.Set("page", strconv.Itoa(v.page))
	}
	return "?" + values.Encode()
}

// choose returns a link to the first page of another board.
func (s *Server) choose(v view, name string, change func(*Board)) choice {
	next := view{v.Board, v.all, 1}
	change(&next.Board)
	runs := s.store.Count(func(b Board) bool { return b == next.Board })
	return choice{name, next.link(), next.Board == v.Board, runs}
}

func (s *Server) showBoard(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	query.Set("game", r.PathValue("game"))
	if g := s.games[r.PathValue("game")]; g != nil {
		for name, value := range map[string]int{"track": 1, "class": g.defaultClass, "laps": g.defaultLaps} {
			if !query.Has(name) {
				query.Set(name, strconv.Itoa(value))
			}
		}
	}
	g, b, err := s.board(query)
	if err != nil {
		p, _ := errors.AsType[problem](err)
		show(w, p.status, "problem.html", errorMessage[p.code])
		return
	}
	v := view{b, query.Get("all") == "1", min(max(number(query, "page"), 1), 1_000_000)}
	from := (v.page - 1) * pageRows
	runs, total := s.store.Page(b, v.all, from, pageRows)

	type line struct {
		entry
		Driver string
	}
	data := struct {
		Game                         *Game
		Track, Class                 string
		Tracks, Classes, Laps, Lists []choice
		Runs                         []line
		Total, First, Last           int
		Faster, Slower               string // links to the other pages of the list
	}{Game: g, Track: g.Tracks[b.Track-1], Class: g.Classes[b.Class-1], Total: total, First: from + 1, Last: from + len(runs)}
	for i, name := range g.Tracks {
		data.Tracks = append(data.Tracks, s.choose(v, name, func(b *Board) { b.Track = i + 1 }))
	}
	for i, name := range g.Classes {
		data.Classes = append(data.Classes, s.choose(v, name, func(b *Board) { b.Class = i + 1 }))
	}
	for _, laps := range g.Laps {
		data.Laps = append(data.Laps, s.choose(v, strconv.Itoa(laps), func(b *Board) { b.Laps = laps }))
	}
	data.Lists = []choice{{Name: "Best run of each player", Link: view{b, false, 1}.link(), IsChosen: !v.all},
		{Name: "All runs", Link: view{b, true, 1}.link(), IsChosen: v.all}}
	for _, e := range entries(runs, from) {
		data.Runs = append(data.Runs, line{e, driverName(g, e.Driver)})
	}
	if v.page > 1 {
		data.Faster = view{b, v.all, v.page - 1}.link()
	}
	if from+len(runs) < total {
		data.Slower = view{b, v.all, v.page + 1}.link()
	}
	show(w, http.StatusOK, "board.html", data)
}

func driverName(g *Game, driver int) string {
	if driver < 1 || driver > len(g.Drivers) {
		return "?"
	}
	return g.Drivers[driver-1]
}
