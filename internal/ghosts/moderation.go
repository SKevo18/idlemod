package ghosts

import (
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/accounts"
	"github.com/moorhuhn-os/restomod/internal/cleantext"
)

const (
	sessionCookie = "session"
	maxForm       = 8 << 10
	maxReason     = 200 // letters
)

// user returns the name of the moderator who sent a request, or an empty text.
func (s *Server) user(r *http.Request) string {
	cookie, err := r.Cookie(sessionCookie)
	if err != nil {
		return ""
	}
	return s.accounts.Who(cookie.Value)
}

// setSession makes the browser keep a token for some seconds, or forget it with a negative number.
func setSession(w http.ResponseWriter, r *http.Request, token string, seconds int) {
	http.SetCookie(w, &http.Cookie{
		Name: sessionCookie, Value: token, Path: "/", MaxAge: seconds, HttpOnly: true, SameSite: http.SameSiteLaxMode,
		// Your own server can run without HTTPS, and then browsers would not send a secure cookie back.
		Secure: r.TLS != nil || r.Header.Get("X-Forwarded-Proto") == "https",
	})
}

type userHandler func(w http.ResponseWriter, r *http.Request, user string)

// forModerators only lets moderators through. Everybody else gets to the login.
func (s *Server) forModerators(next userHandler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user := s.user(r)
		if user == "" {
			http.Redirect(w, r, "/login", http.StatusSeeOther)
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, maxForm)
		next(w, r, user)
	}
}

func (s *Server) forRoot(next userHandler) http.HandlerFunc {
	return s.forModerators(func(w http.ResponseWriter, r *http.Request, user string) {
		if user != accounts.Root {
			s.showProblem(w, r, errRoot)
			return
		}
		next(w, r, user)
	})
}

// allowPassword limits how often an address can try a password.
func (s *Server) allowPassword(r *http.Request) bool {
	address, err := s.addressOf(r)
	if err != nil {
		slog.Error("cannot read the address of a moderator", "error", err)
		return false
	}
	return s.logins.allow(s.store.HashAddress(address))
}

const tooMany = "These were too many attempts. Please wait a quarter of an hour."

// sentence turns an error of the accounts into a text for the page, or returns an empty text for another error.
func sentence(err error) string {
	for _, known := range []error{accounts.ErrWrong, accounts.ErrName, accounts.ErrTaken, accounts.ErrPassword} {
		if errors.Is(err, known) {
			text := known.Error()
			return strings.ToUpper(text[:1]) + text[1:] + "."
		}
	}
	return ""
}

func (s *Server) showLogin(w http.ResponseWriter, r *http.Request) {
	if s.user(r) != "" {
		http.Redirect(w, r, "/moderation", http.StatusSeeOther)
		return
	}
	s.show(w, r, http.StatusOK, "login.html", page{Title: "Login"})
}

func (s *Server) login(w http.ResponseWriter, r *http.Request) {
	if !s.allowPassword(r) {
		s.show(w, r, http.StatusTooManyRequests, "login.html", page{Title: "Login", Content: tooMany})
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxForm)
	token, err := s.accounts.Login(r.PostFormValue("name"), r.PostFormValue("password"))
	if text := sentence(err); text != "" {
		s.show(w, r, http.StatusForbidden, "login.html", page{Title: "Login", Content: text})
		return
	}
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	setSession(w, r, token, int(accounts.SessionTime.Seconds()))
	http.Redirect(w, r, "/moderation", http.StatusSeeOther)
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request) {
	if cookie, err := r.Cookie(sessionCookie); err == nil {
		s.accounts.Logout(cookie.Value)
	}
	setSession(w, r, "", -1)
	http.Redirect(w, r, "/", http.StatusSeeOther)
}

func (s *Server) showNewest(w http.ResponseWriter, r *http.Request, _ string) {
	query := r.URL.Query()
	onlyFlagged, number := query.Get("flagged") == "1", pageNumber(query)
	places, total := s.store.Newest(onlyFlagged, (number-1)*pageRows, pageRows)
	title := "Newest runs"
	if onlyFlagged {
		title = "Flagged runs"
	}
	runs := s.listOf(places, total, number, func(page int) string {
		values := url.Values{"page": {strconv.Itoa(page)}}
		if onlyFlagged {
			values.Set("flagged", "1")
		}
		return "/moderation?" + values.Encode()
	})
	s.show(w, r, http.StatusOK, "moderation.html", page{Title: title, Content: runs})
}

// flag changes the flag of a run with the form on its page.
func (s *Server) flag(w http.ResponseWriter, r *http.Request, user string) {
	p, err := s.place(r)
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	f := Flag{Run: p.ID, By: user}
	if r.PostFormValue("remove") == "" {
		f.Reason, f.Hidden = cleantext.Line(r.PostFormValue("reason"), maxReason), r.PostFormValue("hidden") == "1"
		if f.Reason == "" {
			s.showProblem(w, r, errReason)
			return
		}
	}
	if err := s.store.SetFlag(f); err != nil {
		s.showProblem(w, r, err)
		return
	}
	slog.Info("flag changed", "run", p.ID, "by", user, "reason", f.Reason, "hidden", f.Hidden)
	http.Redirect(w, r, "/runs/"+strconv.Itoa(p.ID), http.StatusSeeOther)
}

// A notice is a text over a form.
type notice struct {
	Text      string
	IsProblem bool
}

func (s *Server) showPassword(w http.ResponseWriter, r *http.Request, _ string) {
	n := notice{}
	if r.URL.Query().Get("changed") == "1" {
		n.Text = "Your password is changed."
	}
	s.show(w, r, http.StatusOK, "password.html", page{Title: "Password", Content: n})
}

func (s *Server) changePassword(w http.ResponseWriter, r *http.Request, user string) {
	refusePassword := func(status int, text string) {
		s.show(w, r, status, "password.html", page{Title: "Password", Content: notice{text, true}})
	}
	password := r.PostFormValue("password")
	if password != r.PostFormValue("repeated") {
		refusePassword(http.StatusBadRequest, "The new password is not the same in both fields.")
		return
	}
	if !s.allowPassword(r) {
		refusePassword(http.StatusTooManyRequests, tooMany)
		return
	}
	err := s.accounts.SetPassword(user, r.PostFormValue("old"), password)
	if errors.Is(err, accounts.ErrWrong) {
		refusePassword(http.StatusForbidden, "The old password is wrong.")
		return
	}
	if text := sentence(err); text != "" {
		refusePassword(http.StatusBadRequest, text)
		return
	}
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	slog.Info("password changed", "by", user)
	// The old session has ended, like all the others of this account.
	token, err := s.accounts.Login(user, password)
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	setSession(w, r, token, int(accounts.SessionTime.Seconds()))
	http.Redirect(w, r, "/password?changed=1", http.StatusSeeOther)
}

// A moderatorsPage has the accounts and, after adding one, its name and password.
type moderatorsPage struct {
	Problem        string
	Name, Password string
	Accounts       []accounts.Account
}

func (s *Server) showAccounts(w http.ResponseWriter, r *http.Request, status int, data moderatorsPage) {
	var err error
	if data.Accounts, err = s.accounts.List(); err != nil {
		s.showProblem(w, r, err)
		return
	}
	s.show(w, r, status, "moderators.html", page{Title: "Moderators", Content: data})
}

func (s *Server) showModerators(w http.ResponseWriter, r *http.Request, _ string) {
	s.showAccounts(w, r, http.StatusOK, moderatorsPage{})
}

// changeModerators adds or removes an account.
func (s *Server) changeModerators(w http.ResponseWriter, r *http.Request, _ string) {
	if name := r.PostFormValue("remove"); name != "" {
		if err := s.accounts.Remove(name); err != nil && !errors.Is(err, accounts.ErrMissing) {
			s.showProblem(w, r, err)
			return
		}
		slog.Info("moderator removed", "name", name)
		http.Redirect(w, r, "/moderators", http.StatusSeeOther)
		return
	}
	name := r.PostFormValue("name")
	password, err := s.accounts.Add(name)
	if text := sentence(err); text != "" {
		s.showAccounts(w, r, http.StatusBadRequest, moderatorsPage{Problem: text})
		return
	}
	if err != nil {
		s.showProblem(w, r, err)
		return
	}
	slog.Info("moderator added", "name", name)
	s.showAccounts(w, r, http.StatusOK, moderatorsPage{Name: name, Password: password})
}
