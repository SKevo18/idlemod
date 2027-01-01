package ghosts

import (
	"cmp"
	"embed"
	"errors"
	"fmt"
	"html/template"
	"log/slog"
	"maps"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"time"

	"github.com/moorhuhn-os/restomod/internal/setup"
)

const (
	pageRows  = 50 // runs on a web page
	maxTitles = 4  // mods in a row of a table
)

//go:embed pages/*.html
var pageFiles embed.FS

var pages = template.Must(template.New("").
	Funcs(template.FuncMap{"clock": clock, "day": day, "hint": func(note string) string { return hints[note] }}).
	ParseFS(pageFiles, "pages/*.html"))

const contentPolicy = "default-src 'none'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"

func clock(milliseconds int) string {
	return fmt.Sprintf("%d:%02d.%02d", milliseconds/60000, milliseconds/1000%60, milliseconds/10%100)
}

func day(t time.Time) string { return t.Format(time.DateOnly) }

// A page is what each template gets.
type page struct {
	Title   string
	Game    string // the ID of the game for the link at the end, or empty
	User    string // the moderator who is logged in, or empty
	Content any
}

func (s *Server) show(w http.ResponseWriter, r *http.Request, status int, name string, p page) {
	p.User = s.user(r)
	header := w.Header()
	header.Set("Content-Type", "text/html; charset=utf-8")
	header.Set("X-Content-Type-Options", "nosniff")
	header.Set("Content-Security-Policy", contentPolicy)
	if p.User != "" {
		header.Set("Cache-Control", "no-store")
	}
	w.WriteHeader(status)
	if err := pages.ExecuteTemplate(w, name, p); err != nil {
		slog.Error("cannot show a page", "page", name, "error", err)
	}
}

func (s *Server) showProblem(w http.ResponseWriter, r *http.Request, err error) {
	p, ok := errors.AsType[problem](err)
	if !ok {
		slog.Error("cannot show a page", "path", r.URL.Path, "error", err)
		p = errServer
	}
	text := cmp.Or(errorMessage[p.code], "The server has a problem.")
	s.show(w, r, p.status, "problem.html", page{Title: "Problem", Content: text})
}

func (s *Server) sortedGames() []*Game {
	return slices.SortedFunc(maps.Values(s.games), func(a, b *Game) int { return cmp.Compare(a.Name, b.Name) })
}

func (s *Server) showGames(w http.ResponseWriter, r *http.Request) {
	type row struct {
		*Game
		Runs int
	}
	var rows []row
	for _, g := range s.sortedGames() {
		rows = append(rows, row{g, s.store.Count(func(b Board) bool { return b.Game == g.ID })})
	}
	s.show(w, r, http.StatusOK, "games.html", page{Title: "Moorhuhn Kart Ghosts", Content: rows})
}

// A choice is a link to the same page with something else.
type choice struct {
	Name     string
	Link     string
	IsChosen bool
	Runs     int
}

// A view is what the page of a game shows.
type view struct {
	Board
	all    bool
	hidden bool // also shows the hidden runs
	page   int
}

func (v view) link() string {
	values := url.Values{"track": {strconv.Itoa(v.Track)}, "class": {strconv.Itoa(v.Class)},
		"laps": {strconv.Itoa(v.Laps)}}
	if v.all {
		values.Set("all", "1")
	}
	if v.hidden {
		values.Set("hidden", "1")
	}
	if v.page > 1 {
		values.Set("page", strconv.Itoa(v.page))
	}
	return "/" + v.Game + "?" + values.Encode()
}

// change returns a link to the first page of another view.
func (v view) change(name string, edit func(*view)) choice {
	next := v
	next.page = 1
	edit(&next)
	isSame := next.Board == v.Board && next.all == v.all && next.hidden == v.hidden
	return choice{Name: name, Link: next.link(), IsChosen: isSame}
}

// choose returns a link to another board with the number of its runs.
func (s *Server) choose(v view, name string, edit func(*Board)) choice {
	c := v.change(name, func(v *view) { edit(&v.Board) })
	edit(&v.Board)
	c.Runs = s.store.Count(func(b Board) bool { return b == v.Board })
	return c
}

// A line is a run in a table.
type line struct {
	entry
	Game                 *Game
	Track, Class, Driver string
	Laps                 int
	Board                string // link to the leaderboard
	Flag                 *Flag
	Mods                 modList
}

// A modList has the titles of the mods for a row of a table. The ones that are not from the app come first.
type modList struct {
	IsKnown bool
	IsOther bool // the game was another version
	Titles  []modTitle
	More    int // mods that are not in the list
}

type modTitle struct {
	Title string
	Note  string // what is unusual, or empty
}

const (
	unofficial = "unofficial"
	edited     = "edited"
	otherGame  = "other game version"
)

var hints = map[string]string{
	unofficial: "This mod is not from the list of the app",
	edited:     "The files of this mod are not the ones that the app downloaded",
	otherGame:  "The mods are made for another version of the game",
}

func note(m setup.Mod) string {
	switch {
	case m.Version == "":
		return unofficial
	case m.Edited:
		return edited
	}
	return ""
}

func titles(used *setup.Setup) modList {
	if used == nil {
		return modList{}
	}
	list := modList{IsKnown: true, IsOther: used.Exe != ""}
	for _, m := range used.Mods {
		// Nobody can submit a run without this mod.
		if m.ID != "time_trials" || !m.IsOfficial() {
			list.Titles = append(list.Titles, modTitle{cmp.Or(m.Title, m.ID), note(m)})
		}
	}
	unusualFirst := func(a, b modTitle) int { return cmp.Compare(min(len(b.Note), 1), min(len(a.Note), 1)) }
	slices.SortStableFunc(list.Titles, unusualFirst)
	if len(list.Titles) > maxTitles {
		list.Titles, list.More = list.Titles[:maxTitles], len(list.Titles)-maxTitles
	}
	return list
}

func (s *Server) lineOf(p Place) line {
	l := line{entry: p.entry(), Laps: p.Laps, Flag: p.Flag, Game: &Game{Name: p.Game}, Track: "?", Class: "?", Driver: "?"}
	l.Board = view{Board: p.Board}.link()
	// A new version of a game can leave out what an old run has.
	if g := s.games[p.Game]; g != nil && g.has(p.Board) {
		l.Game, l.Track, l.Class = g, g.Tracks[p.Track-1], g.Classes[p.Class-1]
		if p.Driver >= 1 && p.Driver <= len(g.Drivers) {
			l.Driver = g.Drivers[p.Driver-1]
		}
	}
	used, err := s.store.Setup(p.Run)
	if err != nil {
		slog.Error("cannot read the setup of a run", "id", p.ID, "error", err)
	}
	l.Mods = titles(used)
	return l
}

// A list is a part of a table with runs, with links to the parts before and after it.
type list struct {
	Lines              []line
	Total, First, Last int
	Before, After      string
}

// listOf shows a page of places. link gives the address of another page.
func (s *Server) listOf(places []Place, total, number int, link func(page int) string) list {
	from := (number - 1) * pageRows
	l := list{Total: total, First: from + 1, Last: from + len(places)}
	for _, p := range places {
		l.Lines = append(l.Lines, s.lineOf(p))
	}
	if number > 1 {
		l.Before = link(number - 1)
	}
	if l.Last < total && len(places) > 0 {
		l.After = link(number + 1)
	}
	return l
}

func pageNumber(query url.Values) int { return min(max(number(query, "page"), 1), 1_000_000) }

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
		s.showProblem(w, r, err)
		return
	}
	v := view{b, query.Get("all") == "1", query.Get("hidden") == "1", pageNumber(query)}
	places, total := s.store.Page(b, v.all, v.hidden, (v.page-1)*pageRows, pageRows)

	data := struct {
		Game                                 *Game
		Track                                string
		Tracks, Classes, Laps, Lists, Hidden []choice
		Runs                                 list
	}{Game: g, Track: g.Tracks[b.Track-1]}
	for i, name := range g.Tracks {
		data.Tracks = append(data.Tracks, s.choose(v, name, func(b *Board) { b.Track = i + 1 }))
	}
	for i, name := range g.Classes {
		data.Classes = append(data.Classes, s.choose(v, name, func(b *Board) { b.Class = i + 1 }))
	}
	for _, laps := range g.Laps {
		data.Laps = append(data.Laps, s.choose(v, strconv.Itoa(laps), func(b *Board) { b.Laps = laps }))
	}
	data.Lists = []choice{v.change("Best run of each player", func(v *view) { v.all = false }),
		v.change("All runs", func(v *view) { v.all = true })}
	if hidden := s.store.Hidden(b); hidden > 0 || v.hidden {
		data.Hidden = []choice{v.change("Leave out", func(v *view) { v.hidden = false }),
			v.change("Show", func(v *view) { v.hidden = true })}
		data.Hidden[1].Runs = hidden
	}
	data.Runs = s.listOf(places, total, v.page, func(page int) string {
		next := v
		next.page = page
		return next.link()
	})
	s.show(w, r, http.StatusOK, "board.html", page{Title: g.Name, Game: g.ID, Content: data})
}

// place returns the run that the path names.
func (s *Server) place(r *http.Request) (Place, error) {
	id, err := strconv.Atoi(r.PathValue("id"))
	if p, ok := s.store.Place(id); ok && err == nil {
		return p, nil
	}
	return Place{}, errNoRun
}

func (s *Server) showRun(w http.ResponseWriter, r *http.Request) {
	p, err := s.place(r)
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	used, err := s.store.Setup(p.Run)
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	type row struct {
		setup.Mod
		Note string
	}
	data := struct {
		line
		Exe  string
		Used []row
	}{line: s.lineOf(p)}
	if used != nil {
		data.Exe = used.Exe
		for _, m := range used.Mods {
			data.Used = append(data.Used, row{m, note(m)})
		}
	}
	s.show(w, r, http.StatusOK, "run.html", page{Title: data.Game.Name, Game: data.Game.ID, Content: data})
}
