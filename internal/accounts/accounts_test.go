package accounts

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"golang.org/x/crypto/bcrypt"
)

func newAccounts(path string) *Accounts {
	a := New(path)
	a.Cost = bcrypt.MinCost
	return a
}

func login(t *testing.T, a *Accounts, name, password string) string {
	t.Helper()
	token, err := a.Login(name, password)
	if err != nil {
		t.Fatalf("Login(%s) = %v", name, err)
	}
	return token
}

func TestPasswords(t *testing.T) {
	path := filepath.Join(t.TempDir(), "new", "accounts.json")
	a := newAccounts(path)
	if _, err := a.Login(Root, ""); !errors.Is(err, ErrWrong) {
		t.Errorf("Login without any account = %v; want ErrWrong", err)
	}
	first, err := a.Reset(Root)
	if err != nil {
		t.Fatal(err)
	}
	anna, err := a.Add("anna")
	if err != nil || anna == first || len(anna) < 20 {
		t.Fatalf("Add = %q, %v; want another long password", anna, err)
	}
	if content, err := os.ReadFile(path); err != nil || strings.Contains(string(content), anna) {
		t.Errorf("the file has the password in it, %v", err)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm()&0o077 != 0 && os.PathSeparator == '/' {
		t.Errorf("others can read the file: %v, %v", info.Mode(), err)
	}
	login(t, a, " Anna ", anna)
	for _, test := range [][2]string{{"anna", first}, {"anna", ""}, {"ben", anna}, {"", ""}} {
		if token, err := a.Login(test[0], test[1]); !errors.Is(err, ErrWrong) || token != "" {
			t.Errorf("Login(%q, %q) = %q, %v; want ErrWrong", test[0], test[1], token, err)
		}
	}
	for name, want := range map[string]error{"anna": ErrTaken, "root": ErrTaken, "a": ErrName, "Ben": ErrName, "b c": ErrName, strings.Repeat("x", 21): ErrName} {
		if _, err := a.Add(name); !errors.Is(err, want) {
			t.Errorf("Add(%q) = %v; want %v", name, err, want)
		}
	}

	for _, test := range []struct {
		old, password string
		want          error
	}{
		{first, "long enough", ErrWrong},
		{anna, "too short", ErrPassword},
		{anna, strings.Repeat("ä", 37), ErrPassword},
		{anna, "long enough", nil},
	} {
		if err := a.SetPassword("anna", test.old, test.password); !errors.Is(err, test.want) {
			t.Errorf("SetPassword(%q, %q) = %v; want %v", test.old, test.password, err, test.want)
		}
	}
	if _, err := a.Login("anna", anna); !errors.Is(err, ErrWrong) {
		t.Errorf("Login with the old password = %v; want ErrWrong", err)
	}
	login(t, a, "anna", "long enough")
	if err := a.Remove(Root); !errors.Is(err, ErrMissing) {
		t.Errorf("Remove(root) = %v; want ErrMissing", err)
	}
}

// A session ends with a new password, with its account, and after a while.
func TestSessions(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		path := filepath.Join(t.TempDir(), "accounts.json")
		a := newAccounts(path)
		password, err := a.Reset(Root)
		if err != nil {
			t.Fatal(err)
		}
		who := func(token, want string) {
			t.Helper()
			if got := a.Who(token); got != want {
				t.Errorf("Who = %q; want %q", got, want)
			}
		}
		one, two := login(t, a, Root, password), login(t, a, Root, password)
		who(one, Root)
		who("", "")
		who("x", "")
		a.Logout(one)
		who(one, "")
		who(two, Root)

		// The command line changes the file while the server runs.
		if password, err = newAccounts(path).Reset(Root); err != nil {
			t.Fatal(err)
		}
		who(two, "")
		three := login(t, a, Root, password)

		anna, err := a.Add("anna")
		if err != nil {
			t.Fatal(err)
		}
		four := login(t, a, "anna", anna)
		who(four, "anna")
		if err := a.Remove("anna"); err != nil {
			t.Fatal(err)
		}
		who(four, "")
		if _, err := a.Add("anna"); err != nil {
			t.Fatal(err)
		}
		who(four, "")

		time.Sleep(SessionTime - time.Second)
		who(three, Root)
		time.Sleep(2 * time.Second)
		who(three, "")
	})
}
