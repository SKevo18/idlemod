// Package accounts has names with passwords in a file, and the sessions of everybody who is logged in.
package accounts

import (
	"cmp"
	"crypto/rand"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"io/fs"
	"log/slog"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"golang.org/x/crypto/bcrypt"
)

// Root is the account that manages the others. Reset creates it.
const Root = "root"

// SessionTime is how long somebody stays logged in.
const SessionTime = 30 * 24 * time.Hour

const (
	minPassword = 10 // letters
	maxPassword = 72 // bytes, because bcrypt takes no more
)

// What can be wrong with the input of a person.
var (
	ErrWrong    = errors.New("the name or the password is wrong")
	ErrName     = errors.New("a name has 2 to 20 small letters or digits")
	ErrTaken    = errors.New("this name is taken")
	ErrPassword = errors.New("a password has at least 10 letters and at most 72")
	ErrMissing  = errors.New("there is no such account")
)

var validName = regexp.MustCompile(`^[a-z0-9]{2,20}$`)

// An Account is a person who can log in.
type Account struct {
	Name    string    `json:"name"`
	Created time.Time `json:"created"`
	Hash    string    `json:"hash"` // of the password, from bcrypt
}

type session struct {
	name string
	hash string // the one of the account at the login. The session ends when the password changes.
	ends time.Time
}

// Accounts are in a JSON file. Each call reads it again, because another process can change it, and a session needs no
// more than that to end with its account.
type Accounts struct {
	Cost int // of bcrypt

	path     string
	nobody   func() string // the hash of a random text, see check
	hashing  sync.Mutex    // one password at a time, so that many logins at once leave time for the rest of the server
	mu       sync.Mutex    // for the file and the sessions
	sessions map[string]session
}

// New returns the accounts of a file, which does not have to exist yet.
func New(path string) *Accounts {
	a := &Accounts{Cost: 12, path: path, sessions: map[string]session{}}
	a.nobody = sync.OnceValue(func() string {
		hash, _ := a.hash(rand.Text()) // fails only for long passwords
		return hash
	})
	return a
}

func (a *Accounts) load() ([]Account, error) {
	data, err := os.ReadFile(a.path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var all []Account
	return all, json.Unmarshal(data, &all)
}

// change lets a function edit the list and writes the file as a whole.
func (a *Accounts) change(edit func([]Account) ([]Account, error)) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	all, err := a.load()
	if err != nil {
		return err
	}
	if all, err = edit(all); err != nil {
		return err
	}
	data, err := json.Marshal(all, jsontext.Multiline(true))
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(a.path), 0o700); err != nil {
		return err
	}
	if err := os.WriteFile(a.path+".new", data, 0o600); err != nil {
		return err
	}
	return os.Rename(a.path+".new", a.path)
}

func find(all []Account, name string) int {
	return slices.IndexFunc(all, func(one Account) bool { return one.Name == name })
}

// List returns all accounts, sorted by name.
func (a *Accounts) List() ([]Account, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	all, err := a.load()
	slices.SortFunc(all, func(a, b Account) int { return cmp.Compare(a.Name, b.Name) })
	return all, err
}

func (a *Accounts) hash(password string) (string, error) {
	a.hashing.Lock()
	defer a.hashing.Unlock()
	hash, err := bcrypt.GenerateFromPassword([]byte(password), a.Cost)
	return string(hash), err
}

func (a *Accounts) matches(hash, password string) bool {
	a.hashing.Lock()
	defer a.hashing.Unlock()
	return bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) == nil
}

// Add creates an account and returns its random password, which nobody can read later.
func (a *Accounts) Add(name string) (password string, err error) {
	if !validName.MatchString(name) {
		return "", ErrName
	}
	password = rand.Text()
	hash, err := a.hash(password)
	if err != nil {
		return "", err
	}
	return password, a.change(func(all []Account) ([]Account, error) {
		if find(all, name) >= 0 {
			return nil, ErrTaken
		}
		return append(all, Account{name, time.Now().UTC().Truncate(time.Second), hash}), nil
	})
}

// Reset gives an account a new random password. It creates the account if there is none.
func (a *Accounts) Reset(name string) (password string, err error) {
	if password, err = a.Add(name); !errors.Is(err, ErrTaken) {
		return password, err
	}
	password = rand.Text()
	return password, a.setPassword(name, password)
}

// Remove deletes an account. Root has to stay, because nobody else can add accounts.
func (a *Accounts) Remove(name string) error {
	return a.change(func(all []Account) ([]Account, error) {
		i := find(all, name)
		if i < 0 || name == Root {
			return nil, ErrMissing
		}
		return slices.Delete(all, i, i+1), nil
	})
}

func (a *Accounts) setPassword(name, password string) error {
	hash, err := a.hash(password)
	if err != nil {
		return err
	}
	return a.change(func(all []Account) ([]Account, error) {
		i := find(all, name)
		if i < 0 {
			return nil, ErrMissing
		}
		all[i].Hash = hash
		return all, nil
	})
}

// SetPassword changes a password for somebody who knows the old one. This ends all sessions of the account.
func (a *Accounts) SetPassword(name, old, password string) error {
	if _, err := a.check(name, old); err != nil {
		return err
	}
	if utf8.RuneCountInString(password) < minPassword || len(password) > maxPassword {
		return ErrPassword
	}
	return a.setPassword(name, password)
}

// check returns the account with a name and a password. An unknown name takes as long as a wrong password, so the time
// of the answer does not tell whether a name exists.
func (a *Accounts) check(name, password string) (Account, error) {
	a.mu.Lock()
	all, err := a.load()
	a.mu.Unlock()
	if err != nil {
		return Account{}, err
	}
	i := find(all, name)
	if i < 0 {
		a.matches(a.nobody(), password)
		return Account{}, ErrWrong
	}
	if !a.matches(all[i].Hash, password) {
		return Account{}, ErrWrong
	}
	return all[i], nil
}

// Login starts a session and returns its secret token.
func (a *Accounts) Login(name, password string) (token string, err error) {
	account, err := a.check(strings.ToLower(strings.TrimSpace(name)), password)
	if err != nil {
		return "", err
	}
	token = rand.Text()
	now := time.Now()
	a.mu.Lock()
	defer a.mu.Unlock()
	maps.DeleteFunc(a.sessions, func(_ string, s session) bool { return now.After(s.ends) })
	a.sessions[token] = session{account.Name, account.Hash, now.Add(SessionTime)}
	return token, nil
}

// Logout ends a session.
func (a *Accounts) Logout(token string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	delete(a.sessions, token)
}

// Who returns the name of the account that a session belongs to, or an empty text if the session is over.
func (a *Accounts) Who(token string) string {
	a.mu.Lock()
	defer a.mu.Unlock()
	s, ok := a.sessions[token]
	if !ok || time.Now().After(s.ends) {
		return ""
	}
	all, err := a.load()
	if err != nil {
		slog.Error("cannot read the accounts", "error", err)
		return ""
	}
	if i := find(all, s.name); i < 0 || all[i].Hash != s.hash {
		delete(a.sessions, token)
		return ""
	}
	return s.name
}
