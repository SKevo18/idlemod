package ghosts

import (
	"bytes"
	"encoding/json/v2"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"golang.org/x/crypto/bcrypt"

	"github.com/moorhuhn-os/restomod/internal/accounts"
	"github.com/moorhuhn-os/restomod/internal/setup"
)

var testGame = &Game{ID: "test", Name: "Test Kart", Drivers: []string{"x", "y"}, Tracks: []string{"Hill", "Lake"},
	Classes: []string{"slow", "fast"}, Laps: []int{1, 3}, defaultClass: 2, defaultLaps: 3}

const testBoard = "game=test&track=1&class=2&laps=3"

type site struct {
	t        *testing.T
	url      string
	store    *Store
	accounts *accounts.Accounts
}

func newSite(t *testing.T, folder string, maxBytes int64) *site {
	t.Helper()
	store, err := Open(folder, maxBytes)
	if err != nil {
		t.Fatal(err)
	}
	moderators := accounts.New(filepath.Join(folder, "accounts.json"))
	moderators.Cost = bcrypt.MinCost
	games := map[string]*Game{"test": testGame}
	server := httptest.NewServer(NewServer(games, store, moderators, "X-Real-IP").Handler())
	t.Cleanup(func() {
		server.Close()
		store.Close()
	})
	return &site{t, server.URL, store, moderators}
}

func (s *site) do(method, path, address string, body []byte) (int, string) {
	s.t.Helper()
	request, err := http.NewRequestWithContext(s.t.Context(), method, s.url+path, bytes.NewReader(body))
	if err != nil {
		s.t.Fatal(err)
	}
	request.Header.Set("X-Real-IP", address)
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		s.t.Fatal(err)
	}
	defer response.Body.Close()
	content, err := io.ReadAll(response.Body)
	if err != nil {
		s.t.Fatal(err)
	}
	return response.StatusCode, string(content)
}

func (s *site) submit(name, address string, milliseconds int) {
	s.t.Helper()
	path := fmt.Sprintf("/api/runs?%s&driver=1&name=%s&time=%d", testBoard, url.QueryEscape(name), milliseconds)
	if status, body := s.do("POST", path, address, fmt.Appendf(nil, "%s %d", name, milliseconds)); status != http.StatusCreated {
		s.t.Fatalf("submit %s = %d %s", name, status, body)
	}
}

type listed struct {
	Total, From int
	Runs        []entry
}

func (s *site) list(options string) listed {
	s.t.Helper()
	status, body := s.do("GET", "/api/runs?"+testBoard+options, "", nil)
	var result listed
	if err := json.Unmarshal([]byte(body), &result, json.MatchCaseInsensitiveNames(true)); err != nil || status != http.StatusOK {
		s.t.Fatalf("list = %d %s, %v", status, body, err)
	}
	return result
}

func (l listed) String() string {
	var parts []string
	for _, e := range l.Runs {
		parts = append(parts, fmt.Sprintf("%d %s %d", e.Rank, e.Name, e.Time))
	}
	return strings.Join(parts, ", ")
}

func TestLeaderboard(t *testing.T) {
	folder := t.TempDir()
	s := newSite(t, folder, 1<<20)
	s.submit("Anna", "192.0.2.1", 70000)
	s.submit("Anna", "192.0.2.1", 60000)
	s.submit("Anna", "192.0.2.1", 80000)
	s.submit("Anna", "192.0.2.2", 65000) // the same name from another address is another player
	s.submit("Ben", "192.0.2.1", 60000)  // the first one with a time stays in front

	tests := []struct{ options, want string }{
		{"", "1 Anna 60000, 2 Ben 60000, 3 Anna 65000"},
		{"&all=1", "1 Anna 60000, 2 Ben 60000, 3 Anna 65000, 4 Anna 70000, 5 Anna 80000"},
		{"&all=1&from=3&limit=1", "4 Anna 70000"},
		{"&from=99", ""},
	}
	for _, test := range tests {
		if got := s.list(test.options).String(); got != test.want {
			t.Errorf("list(%q) = %q, want %q", test.options, got, test.want)
		}
	}
	best := s.list("")
	if best.Runs[0].Address != best.Runs[1].Address || best.Runs[0].Address == best.Runs[2].Address {
		t.Errorf("addresses = %+v, want one code for each address", best.Runs)
	}
	if status, body := s.do("GET", fmt.Sprintf("/api/runs/%d", best.Runs[2].ID), "", nil); status != 200 || body != "Anna 65000" {
		t.Errorf("recording = %d %q", status, body)
	}

	// The same runs again change nothing.
	s.submit("Anna", "192.0.2.1", 60000)
	if got := s.list("&all=1").Total; got != 5 {
		t.Errorf("total after a repeated run = %d, want 5", got)
	}

	// The server stops in the middle of a line and starts again.
	path := filepath.Join(folder, "runs.jsonl")
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(content), "192.0.2") {
		t.Error("the file has an address")
	}
	if err := os.WriteFile(path, append(content, `{"id":6,"ga`...), 0o600); err != nil {
		t.Fatal(err)
	}
	again := newSite(t, folder, 1<<20)
	if got := again.list("&all=1").String(); got != tests[1].want {
		t.Errorf("list after a restart = %q, want %q", got, tests[1].want)
	}
	again.submit("Cleo", "192.0.2.3", 50000)
	third := newSite(t, folder, 1<<20)
	if got := third.list("").Runs[0]; got.Name != "Cleo" || got.ID != 6 || got.Address == best.Runs[0].Address {
		t.Errorf("first after another restart = %+v, want run 6 of Cleo", got)
	}
}

func TestRefusedRuns(t *testing.T) {
	const run = "/api/runs?" + testBoard + "&driver=1&name=A&time=60000"
	tests := []struct {
		name, path string
		body       []byte
		status     int
		code       string
	}{
		{"unknown game", strings.Replace(run, "game=test", "game=other", 1), []byte("x"), 404, "game"},
		{"no track", strings.Replace(run, "track=1", "track=3", 1), []byte("x"), 400, "board"},
		{"other laps", strings.Replace(run, "laps=3", "laps=2", 1), []byte("x"), 400, "board"},
		{"unknown driver", strings.Replace(run, "driver=1", "driver=0", 1), []byte("x"), 400, "run"},
		{"too fast", strings.Replace(run, "time=60000", "time=4999", 1), []byte("x"), 400, "run"},
		{"text as time", strings.Replace(run, "time=60000", "time=NaN", 1), []byte("x"), 400, "run"},
		{"empty name", strings.Replace(run, "name=A", "name=%20%00", 1), []byte("x"), 400, "run"},
		{"no recording", run, nil, 400, "run"},
		{"only a setup", run + "&setup=2", []byte("{}"), 400, "run"},
		{"setup longer than the body", run + "&setup=99", []byte("{}x"), 400, "run"},
		{"negative setup", run + "&setup=-1", []byte("{}x"), 400, "run"},
		{"setup that is no JSON", run + "&setup=2", []byte("{x}"), 400, "run"},
		{"large setup", run + fmt.Sprintf("&setup=%d", setup.MaxSize+1), make([]byte, setup.MaxSize+2), 400, "run"},
		{"large recording", run, make([]byte, maxRecording+1), 413, "large"},
		{"no space", run, make([]byte, 101), 507, "space"},
	}
	s := newSite(t, t.TempDir(), 100)
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			status, body := s.do("POST", test.path, "192.0.2.1", test.body)
			if want := fmt.Sprintf(`{"error":%q}`, test.code); status != test.status || body != want {
				t.Errorf("submit = %d %s, want %d %s", status, body, test.status, want)
			}
		})
	}
	if total := s.list("&all=1").Total; total != 0 {
		t.Errorf("total = %d, want 0", total)
	}
}

func TestLimitForAddress(t *testing.T) {
	s := newSite(t, t.TempDir(), 1<<20)
	for i := range maxPerHour {
		s.submit("A", "192.0.2.1", 60000+i)
	}
	path := "/api/runs?" + testBoard + "&driver=1&name=A&time=59000"
	if status, _ := s.do("POST", path, "192.0.2.1", []byte("x")); status != http.StatusTooManyRequests {
		t.Errorf("run %d of an address = %d, want 429", maxPerHour+1, status)
	}
	if status, _ := s.do("POST", path, "192.0.2.2", []byte("x")); status != http.StatusCreated {
		t.Errorf("run of another address = %d, want 201", status)
	}
}

func TestHashAddress(t *testing.T) {
	s, other := newSite(t, t.TempDir(), 1).store, newSite(t, t.TempDir(), 1).store
	hash := func(address string) string { return s.HashAddress(netip.MustParseAddr(address)) }
	if hash("192.0.2.1") != hash("::ffff:192.0.2.1") {
		t.Error("an IPv4 address in IPv6 form has another hash")
	}
	if hash("2001:db8:0:1::1") != hash("2001:db8:0:1:ffff::2") || hash("2001:db8:0:1::1") == hash("2001:db8:0:2::1") {
		t.Error("the hash of an IPv6 address does not stand for its first half")
	}
	if hash("192.0.2.1") == other.HashAddress(netip.MustParseAddr("192.0.2.1")) {
		t.Error("two servers have the same hash for an address")
	}
}

func TestPages(t *testing.T) {
	s := newSite(t, t.TempDir(), 1<<20)
	s.submit("<script>x</script>", "192.0.2.1", 61234) // the name is cut to 16 letters
	for i := range pageRows {
		s.submit(fmt.Sprintf("P%d", i), "192.0.2.1", 70000+i)
	}
	tests := []struct {
		path   string
		status int
		want   []string
	}{
		{"/", 200, []string{`<a href="/test">Test Kart</a>`, `>51<`}},
		{"/test", 200, []string{"Test Kart: Hill", "&lt;script&gt;x&lt;/scri", "1:01.23", "1 to 50 of 51", `page=2`}},
		{"/test?page=2", 200, []string{"51 to 51 of 51", "Faster"}},
		{"/test?page=9", 200, []string{"There are no more runs"}},
		{"/test?track=2", 200, []string{"Test Kart: Lake", "Be the first one!"}},
		{"/test?track=9", 400, []string{"There is no such track"}},
		{"/other", 404, []string{"There is no such game."}},
	}
	for _, test := range tests {
		status, body := s.do("GET", test.path, "", nil)
		missing := slices.DeleteFunc(slices.Clone(test.want), func(text string) bool { return strings.Contains(body, text) })
		if status != test.status || len(missing) > 0 || strings.Contains(body, "<script>") {
			t.Errorf("GET %s = %d without %q\n%s", test.path, status, missing, body)
		}
	}
}

func TestGames(t *testing.T) {
	games, err := Games()
	if err != nil {
		t.Fatal(err)
	}
	for id, g := range games {
		if !g.has(Board{id, 1, g.defaultClass, g.defaultLaps}) {
			t.Errorf("%s does not have its default board", id)
		}
	}
}
