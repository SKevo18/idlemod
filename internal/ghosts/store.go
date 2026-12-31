package ghosts

import (
	"bufio"
	"bytes"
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
	Size    int       `json:"size"` // of the recording
	Sum     string    `json:"sum"`  // SHA-256 of the recording
}

// ShortAddress is the part of the hash that everybody can see.
func (r *Run) ShortAddress() string { return r.Address[:8] }

type player struct{ name, address string }

// A ranking has the runs of a board, the fastest first.
type ranking struct {
	all  []*Run
	best []*Run // only the fastest one of each player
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

func (b *ranking) list(all bool) []*Run {
	if all {
		return b.all
	}
	return b.best
}

var errFull = errors.New("the server has no space for more ghosts")

// A Store keeps the runs in a folder. The file runs.jsonl has a line for each run, the folder files has the recordings,
// and the file secret has the key for the hashes of the addresses. To remove a run, delete its line while the server is
// not running.
type Store struct {
	folder   string
	maxBytes int64
	secret   []byte

	mu       sync.RWMutex
	log      *os.File // runs.jsonl
	logSize  int64
	runs     map[int]*Run
	rankings map[Board]*ranking
	lastID   int
	bytes    int64 // of all recordings
}

// Open reads the runs in a folder or starts a new one. maxBytes limits the size of all recordings.
func Open(folder string, maxBytes int64) (*Store, error) {
	s := &Store{folder: folder, maxBytes: maxBytes, runs: map[int]*Run{}, rankings: map[Board]*ranking{}}
	if err := os.MkdirAll(filepath.Join(folder, "files"), 0o700); err != nil {
		return nil, err
	}
	var err error
	if s.secret, err = readSecret(filepath.Join(folder, "secret")); err != nil {
		return nil, err
	}
	path := filepath.Join(folder, "runs.jsonl")
	content, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	// The server can stop in the middle of a line. Its run was never confirmed to anybody.
	whole := content[:bytes.LastIndexByte(content, '\n')+1]
	lines := bufio.NewScanner(bytes.NewReader(whole))
	for number := 1; lines.Scan(); number++ {
		r := &Run{}
		if err := json.Unmarshal(lines.Bytes(), r); err != nil {
			return nil, fmt.Errorf("read line %d of %s: %w", number, path, err)
		}
		if len(r.Address) < 8 || s.runs[r.ID] != nil {
			return nil, fmt.Errorf("read line %d of %s: the run is not complete or there twice", number, path)
		}
		s.keep(r)
	}
	if err := lines.Err(); err != nil {
		return nil, fmt.Errorf("read %s: %w", path, err)
	}
	// Without O_APPEND, because Windows cannot shorten a file that is open for appending.
	if s.log, err = os.OpenFile(path, os.O_CREATE|os.O_WRONLY, 0o600); err != nil {
		return nil, err
	}
	s.logSize = int64(len(whole))
	if err := s.log.Truncate(s.logSize); err != nil {
		return nil, errors.Join(err, s.log.Close())
	}
	return s, nil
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
func (s *Store) Close() error { return s.log.Close() }

func (s *Store) keep(r *Run) {
	s.runs[r.ID] = r
	s.lastID = max(s.lastID, r.ID)
	s.bytes += int64(r.Size)
	if s.rankings[r.Board] == nil {
		s.rankings[r.Board] = &ranking{}
	}
	s.rankings[r.Board].add(r)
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

// Add saves a run with its recording and returns it with its ID and date. The same run again gives the one that is there.
func (s *Store) Add(r Run, recording []byte) (*Run, error) {
	sum := sha256.Sum256(recording)
	r.Sum, r.Size, r.Date = hex.EncodeToString(sum[:]), len(recording), time.Now().UTC().Truncate(time.Second)

	s.mu.Lock()
	defer s.mu.Unlock()
	if known := s.rankings[r.Board]; known != nil {
		same := func(other *Run) bool {
			return other.Time == r.Time && other.Sum == r.Sum && other.Name == r.Name && other.Address == r.Address
		}
		if i := slices.IndexFunc(known.all, same); i >= 0 {
			return known.all[i], nil
		}
	}
	if s.bytes+int64(r.Size) > s.maxBytes {
		return nil, errFull
	}
	r.ID = s.lastID + 1
	line, err := json.Marshal(r)
	if err != nil {
		return nil, err
	}
	if err := os.WriteFile(s.filePath(r.ID), recording, 0o600); err != nil {
		return nil, err
	}
	n, err := s.log.WriteAt(append(line, '\n'), s.logSize)
	if err != nil {
		return nil, errors.Join(err, s.log.Truncate(s.logSize))
	}
	s.logSize += int64(n)
	s.keep(&r)
	return &r, nil
}

// Rank returns the place of a run, starting at 1. A slower run of the same player has no place among the best ones, so
// it gets the one that it would have.
func (s *Store) Rank(r *Run, all bool) int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	i, _ := slices.BinarySearchFunc(s.rankings[r.Board].list(all), r, compareRuns)
	return i + 1
}

// Page returns up to limit runs of a board from a position on, and the number of all its runs.
func (s *Store) Page(b Board, all bool, from, limit int) ([]*Run, int) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	known := s.rankings[b]
	if known == nil {
		return nil, 0
	}
	list := known.list(all)
	from = min(max(from, 0), len(list))
	return slices.Clone(list[from:min(from+limit, len(list))]), len(list)
}

// Count returns the number of runs on the boards that a function chooses.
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
