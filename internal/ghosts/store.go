package ghosts

import (
	"cmp"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io/fs"
	"net/netip"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"sync"
	"time"

	"github.com/moorhuhn-os/restomod/internal/setup"
)

// A Board is a leaderboard. Only runs with the same track, class and laps can be compared.
type Board struct {
	Game  string `json:"game"`
	Track int    `json:"track"`
	Class int    `json:"class"`
	Laps  int    `json:"laps"`
}

// A Run is a time trial that somebody submitted.
type Run struct {
	ID int `json:"id"`
	Board
	Driver  int       `json:"driver"`
	Name    string    `json:"name"`
	Time    int       `json:"time"`    // milliseconds
	Address string    `json:"address"` // see Store.HashAddress
	Date    time.Time `json:"date"`
	Size    int       `json:"size"`           // of the recording
	Sum     string    `json:"sum"`            // SHA-256 of the recording
	Setup   int       `json:"setup,omitzero"` // size of the setup, or 0 if the game did not send one
}

// ShortAddress is the part of the hash that everybody can see.
func (r *Run) ShortAddress() string { return r.Address[:8] }

type player struct{ name, address string }

// A ranking has the runs of a board, the fastest first.
type ranking struct {
	all    []*Run
	best   []*Run // only the fastest one of each player
	hidden []*Run // the ones that a moderator has hidden, which are not in the other lists
}

func compareRuns(a, b *Run) int { return cmp.Or(cmp.Compare(a.Time, b.Time), cmp.Compare(a.ID, b.ID)) }

func insertRun(list []*Run, r *Run) []*Run {
	i, _ := slices.BinarySearchFunc(list, r, compareRuns)
	return slices.Insert(list, i, r)
}

func (b *ranking) add(r *Run) {
	b.all = insertRun(b.all, r)
	who := player{r.Name, r.Address}
	i := slices.IndexFunc(b.best, func(other *Run) bool { return player{other.Name, other.Address} == who })
	if i >= 0 {
		if compareRuns(b.best[i], r) < 0 {
			return
		}
		b.best = slices.Delete(b.best, i, i+1)
	}
	b.best = insertRun(b.best, r)
}

var errFull = errors.New("the server has no space for more ghosts")

// A Store keeps the runs in a folder. The file runs.jsonl has a line for each run, and flags.jsonl one for each change
// of a flag. The folder files has the recordings and the setups, and the file secret has the key for the hashes of the
// addresses. To remove a run, delete its line while the server is not running.
type Store struct {
	folder   string
	maxBytes int64
	secret   []byte

	mu       sync.RWMutex
	runLog   *journal
	flagLog  *journal
	runs     map[int]*Run
	flags    map[int]*Flag // by the ID of the run
	rankings map[Board]*ranking
	lastID   int
	bytes    int64 // of all recordings and setups
}

// Open reads the runs in a folder or starts a new one. maxBytes limits the size of all recordings and setups.
func Open(folder string, maxBytes int64) (*Store, error) {
	s := &Store{folder: folder, maxBytes: maxBytes, runs: map[int]*Run{}, flags: map[int]*Flag{},
		rankings: map[Board]*ranking{}}
	if err := os.MkdirAll(filepath.Join(folder, "files"), 0o700); err != nil {
		return nil, err
	}
	var err error
	if s.secret, err = readSecret(filepath.Join(folder, "secret")); err != nil {
		return nil, err
	}
	if s.flagLog, err = openJournal(filepath.Join(folder, "flags.jsonl"), s.readFlag); err != nil {
		return nil, err
	}
	if s.runLog, err = openJournal(filepath.Join(folder, "runs.jsonl"), s.readRun); err != nil {
		return nil, errors.Join(err, s.flagLog.file.Close())
	}
	return s, nil
}

func (s *Store) readRun(line []byte) error {
	r := &Run{}
	if err := json.Unmarshal(line, r); err != nil {
		return err
	}
	if len(r.Address) < 8 || s.runs[r.ID] != nil {
		return errors.New("the run is not complete or there twice")
	}
	s.keep(r)
	return nil
}

func readSecret(path string) ([]byte, error) {
	secret, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		secret = make([]byte, 32)
		rand.Read(secret)
		return secret, os.WriteFile(path, secret, 0o600)
	}
	if err == nil && len(secret) < 32 {
		err = fmt.Errorf("%s is too short", path)
	}
	return secret, err
}

// Close ends the writing.
func (s *Store) Close() error { return errors.Join(s.runLog.file.Close(), s.flagLog.file.Close()) }

func (s *Store) keep(r *Run) {
	s.runs[r.ID] = r
	s.lastID = max(s.lastID, r.ID)
	s.bytes += int64(r.Size + r.Setup)
	if s.rankings[r.Board] == nil {
		s.rankings[r.Board] = &ranking{}
	}
	s.rank(r)
}

// rank puts a run into the ranking of its board.
func (s *Store) rank(r *Run) {
	board := s.rankings[r.Board]
	if s.isHidden(r) {
		board.hidden = insertRun(board.hidden, r)
	} else {
		board.add(r)
	}
}

// HashAddress turns an IP address into a text that tells players apart. Without the secret, trying all addresses would
// give the address back. An IPv6 connection has at least 64 bits for itself, so only the first half counts.
func (s *Store) HashAddress(address netip.Addr) string {
	address = address.Unmap().WithZone("")
	if address.Is6() {
		prefix, _ := address.Prefix(64) // cannot fail, 64 is a valid length
		address = prefix.Addr()
	}
	hash := hmac.New(sha256.New, s.secret)
	hash.Write(address.AsSlice())
	return hex.EncodeToString(hash.Sum(nil)[:16])
}

func (s *Store) filePath(id int) string {
	return filepath.Join(s.folder, "files", strconv.Itoa(id))
}

func (s *Store) setupPath(id int) string { return s.filePath(id) + ".json" }

// Add saves a run with its recording and its setup, which can be nil. It returns the run with its ID and date. The same
// run again gives the one that is there.
func (s *Store) Add(r Run, recording []byte, used *setup.Setup) (*Run, error) {
	sum := sha256.Sum256(recording)
	r.Sum, r.Size, r.Date = hex.EncodeToString(sum[:]), len(recording), time.Now().UTC().Truncate(time.Second)
	var setupJSON []byte
	if used != nil {
		var err error
		if setupJSON, err = json.Marshal(used); err != nil {
			return nil, err
		}
		r.Setup = len(setupJSON)
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	if known := s.rankings[r.Board]; known != nil {
		same := func(other *Run) bool {
			return other.Time == r.Time && other.Sum == r.Sum && other.Name == r.Name && other.Address == r.Address
		}
		for _, list := range [][]*Run{known.all, known.hidden} {
			if i := slices.IndexFunc(list, same); i >= 0 {
				return list[i], nil
			}
		}
	}
	if s.bytes+int64(r.Size+r.Setup) > s.maxBytes {
		return nil, errFull
	}
	r.ID = s.lastID + 1
	if err := os.WriteFile(s.filePath(r.ID), recording, 0o600); err != nil {
		return nil, err
	}
	if r.Setup > 0 {
		if err := os.WriteFile(s.setupPath(r.ID), setupJSON, 0o600); err != nil {
			return nil, err
		}
	}
	if err := s.runLog.add(r); err != nil {
		return nil, err
	}
	s.keep(&r)
	return &r, nil
}

// Rank returns the place of a run among the best ones of all players, starting at 1. A slower run of the same player
// has no place there, and a hidden run has none at all, so they get the one that they would have.
func (s *Store) Rank(r *Run) int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	i, _ := slices.BinarySearchFunc(s.rankings[r.Board].best, r, compareRuns)
	return i + 1
}

// Page returns up to limit runs of a board from a position on, and the number of all its runs. With hidden ones, these
// are between the others but have no rank.
func (s *Store) Page(b Board, all, withHidden bool, from, limit int) ([]Place, int) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	known := s.rankings[b]
	if known == nil {
		return nil, 0
	}
	list := known.best
	if all {
		list = known.all
	}
	if withHidden {
		list = slices.Concat(list, known.hidden)
		slices.SortFunc(list, compareRuns)
	}
	var places []Place
	rank := 0
	for i, r := range list[:min(from+limit, len(list))] {
		p := Place{Run: r, Flag: s.flags[r.ID]}
		if !s.isHidden(r) {
			rank++
			p.Rank = rank
		}
		if i >= from {
			places = append(places, p)
		}
	}
	return places, len(list)
}

// Hidden returns the number of hidden runs of a board.
func (s *Store) Hidden(b Board) int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if known := s.rankings[b]; known != nil {
		return len(known.hidden)
	}
	return 0
}

// Count returns the number of runs on the boards that a function chooses, without the hidden ones.
func (s *Store) Count(counts func(Board) bool) int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	count := 0
	for b, known := range s.rankings {
		if counts(b) {
			count += len(known.all)
		}
	}
	return count
}

// Recording returns what Add got with a run.
func (s *Store) Recording(id int) ([]byte, error) {
	s.mu.RLock()
	r := s.runs[id]
	s.mu.RUnlock()
	if r == nil {
		return nil, fs.ErrNotExist
	}
	return os.ReadFile(s.filePath(id))
}

// Setup returns the setup of a run, or nil if the game did not send one.
func (s *Store) Setup(r *Run) (*setup.Setup, error) {
	if r.Setup == 0 {
		return nil, nil
	}
	data, err := os.ReadFile(s.setupPath(r.ID))
	if err != nil {
		return nil, err
	}
	return setup.Parse(data)
}
