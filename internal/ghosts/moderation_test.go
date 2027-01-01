package ghosts

import (
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"regexp"
	"strings"
	"testing"

	"github.com/moorhuhn-os/restomod/internal/accounts"
)

// A browser keeps cookies and follows redirects.
type browser struct {
	*site
	client *http.Client
}

func (s *site) browser() *browser {
	jar, err := cookiejar.New(nil)
	if err != nil {
		s.t.Fatal(err)
	}
	return &browser{s, &http.Client{Jar: jar}}
}

func (b *browser) send(method, path string, form url.Values, header http.Header) (int, string) {
	b.t.Helper()
	request, err := http.NewRequestWithContext(b.t.Context(), method, b.url+path, strings.NewReader(form.Encode()))
	if err != nil {
		b.t.Fatal(err)
	}
	request.Header.Set("X-Real-IP", "192.0.2.9")
	if form != nil {
		request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	for name, values := range header {
		request.Header[name] = values
	}
	response, err := b.client.Do(request)
	if err != nil {
		b.t.Fatal(err)
	}
	defer response.Body.Close()
	content, err := io.ReadAll(response.Body)
	if err != nil {
		b.t.Fatal(err)
	}
	return response.StatusCode, string(content)
}

func (b *browser) get(path string) (int, string) { b.t.Helper(); return b.send("GET", path, nil, nil) }

func (b *browser) post(path string, pairs ...string) (int, string) {
	b.t.Helper()
	form := url.Values{}
	for i := 0; i < len(pairs); i += 2 {
		form.Set(pairs[i], pairs[i+1])
	}
	return b.send("POST", path, form, nil)
}

// loggedIn returns a browser with a session.
func (s *site) loggedIn(name, password string) *browser {
	s.t.Helper()
	b := s.browser()
	if status, body := b.post("/login", "name", name, "password", password); status != 200 || !strings.Contains(body, "Log out") {
		s.t.Fatalf("login of %s = %d %s", name, status, body)
	}
	return b
}

func (s *site) root() *browser {
	s.t.Helper()
	password, err := s.accounts.Reset(accounts.Root)
	if err != nil {
		s.t.Fatal(err)
	}
	return s.loggedIn(accounts.Root, password)
}

// has checks that a page has some texts. A text with a leading ! must not be there.
func (b *browser) has(path string, texts ...string) {
	b.t.Helper()
	_, body := b.get(path)
	for _, text := range texts {
		unwanted, isUnwanted := strings.CutPrefix(text, "!")
		if isUnwanted && strings.Contains(body, unwanted) {
			b.t.Errorf("GET %s has %q\n%s", path, unwanted, body)
		} else if !isUnwanted && !strings.Contains(body, text) {
			b.t.Errorf("GET %s does not have %q\n%s", path, text, body)
		}
	}
}

func TestMods(t *testing.T) {
	folder := t.TempDir()
	s := newSite(t, folder, 1<<20)
	used := `{"exe":"4444444ddd","mods":[{"id":"time_trials","title":"Time Trials","version":"1111111aaa"},` +
		`{"id":"opponents","title":"Opponents","version":"2222222bbb","values":{"ahead_speed":"0.5"}},` +
		`{"id":"camera","title":"Camera","version":"3333333ccc","edited":true},{"id":"fast","title":"<b>Fast</b>"}]}`
	path := fmt.Sprintf("/api/runs?%s&driver=1&name=A&time=60000&setup=%d", testBoard, len(used))
	if status, body := s.do("POST", path, "192.0.2.1", []byte(used+"recording")); status != http.StatusCreated {
		t.Fatalf("submit = %d %s", status, body)
	}
	s.submit("B", "192.0.2.1", 70000)
	if _, recording := s.do("GET", "/api/runs/1", "", nil); recording != "recording" {
		t.Errorf("recording = %q; want it without the setup", recording)
	}
	if _, body := s.do("GET", "/api/runs?"+testBoard, "", nil); strings.Contains(body, "Camera") || strings.Contains(body, "setup") {
		t.Errorf("the game gets the mods: %s", body)
	}
	for _, site := range []*site{s, newSite(t, folder, 1<<20)} { // also after a restart
		b := site.browser()
		b.has("/test", "other game version</font>, <font", "Camera (edited)", "&lt;b&gt;Fast&lt;/b&gt; (unofficial)", "Opponents", "!Time Trials,", "unknown")
		b.has("/runs/1", "ahead_speed: <b>0.5</b>", "<tt>2222222</tt>", "Time Trials <font", "unknown <tt>4444444</tt>", "!<b>Fast", "!Flag this run")
		b.has("/runs/2", "did not say which mods", "!Game version")
		b.has("/runs/3", "There is no such run.")
	}
}

func TestFlags(t *testing.T) {
	folder := t.TempDir()
	s := newSite(t, folder, 1<<20)
	s.submit("Anna", "192.0.2.1", 50000) // run 1
	s.submit("Anna", "192.0.2.1", 70000)
	s.submit("Ben", "192.0.2.1", 60000)
	lists := func(s *site, best, all string) {
		t.Helper()
		if got := s.list("").String(); got != best {
			t.Errorf("best runs = %q; want %q", got, best)
		}
		if got := s.list("&all=1").String(); got != all {
			t.Errorf("all runs = %q; want %q", got, all)
		}
	}
	const best, all = "1 Anna 50000, 2 Ben 60000", "1 Anna 50000, 2 Ben 60000, 3 Anna 70000"

	visitor := s.browser()
	if _, body := visitor.post("/runs/1", "reason", "too fast", "hidden", "1"); !strings.Contains(body, "<h2>Login</h2>") {
		t.Errorf("a visitor gets %s; want the login", body)
	}
	lists(s, best, all)

	root := s.root()
	root.post("/runs/1", "reason", "<too> fast")
	lists(s, best, all)
	visitor.has("/test", "Flagged:", "&lt;too&gt; fast", "!Hidden runs:", "!Change")
	visitor.has("/runs/1", "Flagged:", "!root")
	root.has("/runs/1", "(root, ", "Change the flag")
	root.has("/moderation?flagged=1", "1 to 1 of 1", "0:50.00")
	root.has("/moderation", "1 to 3 of 3")

	// A hidden run is gone for the games, and the next best one of the player counts.
	const withoutRun1 = "1 Ben 60000, 2 Anna 70000"
	root.post("/runs/1", "reason", "cheat", "hidden", "1")
	lists(s, withoutRun1, withoutRun1)
	visitor.has("/test", "!0:50.00", "Hidden runs:", "Show</a> <small>(1)</small>")
	visitor.has("/test?hidden=1", "0:50.00", "Hidden:", "cheat", "Leave out</a>")
	visitor.has("/", `<td align="right">2</td>`)
	s.submit("Anna", "192.0.2.1", 50000) // the same run again stays hidden
	again := newSite(t, folder, 1<<20)
	lists(again, withoutRun1, withoutRun1)

	if status, body := root.post("/runs/1", "reason", " \t ", "hidden", "1"); status != 400 || !strings.Contains(body, "needs a reason") {
		t.Errorf("flag without a reason = %d %s", status, body)
	}
	if status, _ := root.post("/runs/9", "reason", "x"); status != 404 {
		t.Errorf("flag of a missing run = %d; want 404", status)
	}
	lists(s, withoutRun1, withoutRun1)
	root.post("/runs/1", "reason", "cheat", "hidden", "1", "remove", "Remove the flag")
	lists(s, best, all)
	visitor.has("/runs/1", "!Flagged", "!Hidden", "(rank 1)")
	visitor.has("/runs/2", "1:10.00", "!(rank") // not the best one of the player
}

func TestLogin(t *testing.T) {
	s := newSite(t, t.TempDir(), 1<<20)
	s.submit("Anna", "192.0.2.1", 50000)
	password, err := s.accounts.Reset(accounts.Root)
	if err != nil {
		t.Fatal(err)
	}
	visitor := s.browser()
	visitor.has("/", `<a href="/login">Login</a>`, "!Log out")
	for _, path := range []string{"/moderation", "/moderators", "/password"} {
		visitor.has(path, "<h2>Login</h2>")
	}
	if status, body := visitor.post("/login", "name", "root", "password", "wrong"); status != 403 || !strings.Contains(body, "The name or the password is wrong.") {
		t.Errorf("wrong password = %d %s", status, body)
	}

	root := s.loggedIn("root", password)
	root.has("/", "!Login</a>", "Log out", `href="/moderators"`)
	for name, header := range map[string]http.Header{
		"another website": {"Sec-Fetch-Site": {"cross-site"}},
		"a subdomain":     {"Sec-Fetch-Site": {"same-site"}},
		"an old browser":  {"Origin": {"https://example.com"}},
	} {
		if status, _ := root.send("POST", "/runs/1", url.Values{"reason": {"x"}, "hidden": {"1"}}, header); status != 403 {
			t.Errorf("a form of %s = %d; want 403", name, status)
		}
	}
	if total := s.list("").Total; total != 1 {
		t.Errorf("total = %d; want the run to stay", total)
	}

	// The proxy says that the browser uses HTTPS.
	request, _ := http.NewRequestWithContext(t.Context(), "POST", s.url+"/login",
		strings.NewReader(url.Values{"name": {"root"}, "password": {password}}.Encode()))
	request.Header = http.Header{"Content-Type": {"application/x-www-form-urlencoded"}, "X-Real-Ip": {"192.0.2.9"}, "X-Forwarded-Proto": {"https"}}
	response, err := http.DefaultTransport.RoundTrip(request)
	if err != nil {
		t.Fatal(err)
	}
	response.Body.Close()
	if c := response.Cookies(); len(c) != 1 || !c[0].Secure || !c[0].HttpOnly || c[0].SameSite != http.SameSiteLaxMode {
		t.Errorf("cookies = %v; want a secure one that scripts cannot read", c)
	}

	root.post("/logout")
	root.has("/", "!Log out")

	for range maxLogins {
		visitor.post("/login", "name", "root", "password", "wrong")
	}
	if status, _ := visitor.post("/login", "name", "root", "password", password); status != http.StatusTooManyRequests {
		t.Errorf("login after %d attempts = %d; want 429", maxLogins, status)
	}
}

func TestModerators(t *testing.T) {
	s := newSite(t, t.TempDir(), 1<<20)
	s.submit("Anna", "192.0.2.1", 50000)
	root := s.root()
	status, body := root.post("/moderators", "name", "ben")
	password := regexp.MustCompile(`<tt>([A-Z2-7]{20,})</tt>`).FindStringSubmatch(body)
	if status != 200 || password == nil {
		t.Fatalf("add = %d %s", status, body)
	}
	root.has("/moderators", "ben", "!"+password[1])
	for name, want := range map[string]string{"ben": "This name is taken.", "B B": "A name has 2 to 20 small letters or digits."} {
		if status, body := root.post("/moderators", "name", name); status != 400 || !strings.Contains(body, want) {
			t.Errorf("add %q = %d %s; want %s", name, status, body, want)
		}
	}

	ben, otherBen := s.loggedIn("ben", password[1]), s.loggedIn("ben", password[1])
	ben.has("/", "!/moderators")
	if status, body := ben.post("/moderators", "name", "cleo"); status != 403 || !strings.Contains(body, "Only root can do this.") {
		t.Errorf("a moderator adds another one = %d %s", status, body)
	}
	ben.post("/runs/1", "reason", "cheat")
	root.has("/runs/1", "(ben, ")

	for _, test := range []struct{ old, password, repeated, want string }{
		{"wrong", "my new password", "my new password", "The old password is wrong."},
		{password[1], "my new password", "my new passwort", "not the same in both fields"},
		{password[1], "short", "short", "A password has at least 10 letters"},
		{password[1], "my new password", "my new password", "Your password is changed."},
	} {
		if _, body := ben.post("/password", "old", test.old, "password", test.password, "repeated", test.repeated); !strings.Contains(body, test.want) {
			t.Errorf("change to %q = %s; want %s", test.password, body, test.want)
		}
	}
	ben.has("/moderation", "Newest runs</h2>")
	otherBen.has("/moderation", "<h2>Login</h2>")

	root.post("/moderators", "remove", "ben")
	ben.has("/moderation", "<h2>Login</h2>")
	root.post("/moderators", "remove", "root")
	root.has("/moderators", "!ben", "root</td>")
}
