// Package ghosts is the server for the leaderboards of time trials. Players submit their runs with a recording, and
// others can download it to race against it. The server only stores the recordings and does not know what is in them.
//
// The games only get the leaderboards. The mods that a player had, flags and hidden runs are on the web pages, where
// moderators can log in.
package ghosts

import (
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"time"

	"github.com/moorhuhn-os/restomod/internal/accounts"
	"github.com/moorhuhn-os/restomod/internal/multiplayer"
	"github.com/moorhuhn-os/restomod/internal/setup"
)

const (
	maxRecording = 512 << 10
	minTime      = 5_000     // milliseconds
	maxTime      = 3_600_000 // milliseconds
	maxPage      = 100
	maxPerHour   = 120 // submitted runs of one address
	maxLogins    = 20  // attempts of one address in a quarter of an hour
)

// A Server answers the mods and shows the leaderboards as web pages.
type Server struct {
	games    map[string]*Game
	store    *Store
	accounts *accounts.Accounts
	ipHeader string

	submits limiter
	logins  limiter
}

// NewServer returns a server for some games. ipHeader is the header in which a reverse proxy gives the address of the
// player. It is empty if there is no proxy, because then anybody could send it.
func NewServer(games map[string]*Game, store *Store, moderators *accounts.Accounts, ipHeader string) *Server {
	return &Server{
		games: games, store: store, accounts: moderators, ipHeader: ipHeader,
		submits: limiter{most: maxPerHour, interval: time.Hour},
		logins:  limiter{most: maxLogins, interval: 15 * time.Minute},
	}
}

// Handler returns the pages and the API for the games:
//
//	GET  /api/runs?game=mhk_2&track=1&class=1&laps=3&all=1&from=0&limit=50
//	     a part of a leaderboard, with all=1 all runs and otherwise only the best one of each player
//	POST /api/runs?game=mhk_2&track=1&class=1&laps=3&driver=1&name=A&time=73500&setup=120
//	     submits a run with its time in milliseconds. The body has the setup.Setup of the game as JSON and then the
//	     recording. setup is the size of the first part in bytes, or 0 without one.
//	GET  /api/runs/{id}
//	     the recording
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", s.showGames)
	mux.HandleFunc("GET /{game}", s.showBoard)
	mux.HandleFunc("GET /runs/{id}", s.showRun)
	mux.HandleFunc("GET /login", s.showLogin)
	mux.HandleFunc("POST /login", s.login)
	mux.HandleFunc("POST /logout", s.logout)
	mux.HandleFunc("GET /moderation", s.forModerators(s.showNewest))
	mux.HandleFunc("POST /runs/{id}", s.forModerators(s.flag))
	mux.HandleFunc("GET /password", s.forModerators(s.showPassword))
	mux.HandleFunc("POST /password", s.forModerators(s.changePassword))
	mux.HandleFunc("GET /moderators", s.forRoot(s.showModerators))
	mux.HandleFunc("POST /moderators", s.forRoot(s.changeModerators))
	mux.HandleFunc("GET /api/runs", s.list)
	mux.HandleFunc("POST /api/runs", s.submit)
	mux.HandleFunc("GET /api/runs/{id}", s.download)
	// Other websites cannot use the login of a moderator. The games are no browsers, so this does not stop them.
	return http.NewCrossOriginProtection().Handler(mux)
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
	errRoot      = problem{http.StatusForbidden, "root"}
	errReason    = problem{http.StatusBadRequest, "reason"}
	errorMessage = map[string]string{"game": "There is no such game.", "missing": "There is no such run.",
		"board": "There is no such track, class or number of laps.", "root": "Only root can do this.",
		"reason": "A flag needs a reason."}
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

func (p Place) entry() entry {
	return entry{p.ID, p.Rank, p.Name, p.Time, p.Driver, p.ShortAddress(), p.Date.Format(time.DateOnly)}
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
	places, total := s.store.Page(b, query.Get("all") == "1", false, from, limit)
	runs := make([]entry, len(places))
	for i, p := range places {
		runs[i] = p.entry()
	}
	answer(w, http.StatusOK, struct {
		Total int     `json:"total"`
		From  int     `json:"from"`
		Runs  []entry `json:"runs"`
	}{total, from, runs})
}

func (s *Server) addressOf(r *http.Request) (netip.Addr, error) {
	if s.ipHeader != "" {
		return netip.ParseAddr(r.Header.Get(s.ipHeader))
	}
	at, err := netip.ParseAddrPort(r.RemoteAddr)
	return at.Addr(), err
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
	if !s.submits.allow(hash) {
		refuse(w, errTooMany)
		return
	}
	used, recording, err := readRun(w, r, number(query, "setup"))
	if err != nil {
		refuse(w, err)
		return
	}
	run, err := s.store.Add(Run{Board: b, Driver: driver, Name: name, Time: milliseconds, Address: hash}, recording, used)
	if errors.Is(err, errFull) {
		slog.Warn("no space for a run")
		err = errNoSpace
	}
	if err != nil {
		refuse(w, err)
		return
	}
	slog.Info("run submitted", "game", g.ID, "id", run.ID, "address", run.ShortAddress())
	answer(w, http.StatusCreated, map[string]int{"id": run.ID, "rank": s.store.Rank(run)})
}

// readRun reads the body of a submitted run, which starts with a setup of some bytes.
func readRun(w http.ResponseWriter, r *http.Request, setupSize int) (*setup.Setup, []byte, error) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, setup.MaxSize+maxRecording))
	if _, isTooLarge := errors.AsType[*http.MaxBytesError](err); isTooLarge {
		return nil, nil, errTooLarge
	}
	if err != nil || setupSize < 0 || setupSize > setup.MaxSize || setupSize >= len(body) {
		return nil, nil, errRun
	}
	recording := body[setupSize:]
	if len(recording) > maxRecording {
		return nil, nil, errTooLarge
	}
	if setupSize == 0 {
		return nil, recording, nil
	}
	used, err := setup.Parse(body[:setupSize])
	if err != nil {
		return nil, nil, errRun
	}
	return used, recording, nil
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
