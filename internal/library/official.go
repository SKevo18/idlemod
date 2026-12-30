package library

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"time"

	"github.com/SKevo18/idlemod/internal/mod"
)

const (
	officialMods = "official-mods" // downloaded mods from the repository
	catalogFile  = "catalog.json"  // the last list of official mods, so that they also show without internet
)

var (
	// ErrNoMod is returned for an official mod that does not exist.
	ErrNoMod = errors.New("there is no such mod")
	// ErrInUse is returned when a mod would change while its game runs.
	ErrInUse = errors.New("close the game before you change this mod")
)

// loadCatalog reads the last list of official mods.
func (l *Library) loadCatalog() error {
	data, err := os.ReadFile(filepath.Join(l.dir, catalogFile))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if json.Unmarshal(data, &l.catalog) != nil {
		l.catalog = catalog{} // it is only a copy, so the next refresh repairs it
	}
	return nil
}

// RefreshMods gets the current list of official mods. It does not download the mods.
func (l *Library) RefreshMods(ctx context.Context) error {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	l.mu.Lock()
	old := l.catalog
	l.mu.Unlock()
	c, err := l.repository.catalog(ctx, old)
	if err != nil {
		return err
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	l.catalog = c
	return l.writeJSON(catalogFile, c)
}

// DownloadMod gets an official mod, or its new version.
func (l *Library) DownloadMod(ctx context.Context, gameID, id string) (err error) {
	l.mu.Lock()
	commit, m := l.catalog.Commit, l.catalog.find(gameID, id)
	l.mu.Unlock()
	if m == nil {
		return ErrNoMod
	}
	temp, err := os.MkdirTemp(l.dir, "download-")
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, os.RemoveAll(temp)) }()
	unfinished := filepath.Join(temp, id)
	if err := os.Mkdir(unfinished, 0o755); err != nil {
		return err
	}
	if err := l.repository.download(ctx, commit, m, unfinished); err != nil {
		return fmt.Errorf("download %s: %w", m.Mod.Title, err)
	}

	l.mu.Lock()
	defer l.mu.Unlock()
	if err := l.removeOfficial(gameID, id); err != nil {
		return err
	}
	if err := os.MkdirAll(l.officialDir(gameID), 0o755); err != nil {
		return err
	}
	if err := os.Rename(unfinished, filepath.Join(l.officialDir(gameID), id)); err != nil {
		return err
	}
	l.settings.Versions[versionKey(gameID, id)] = m.Version
	return l.save()
}

// RemoveMod deletes a downloaded official mod and turns it off.
func (l *Library) RemoveMod(gameID, id string) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if err := l.removeOfficial(gameID, id); err != nil {
		return err
	}
	for _, e := range l.games {
		active := l.settings.Mods[e.Dir]
		if i := slices.Index(active, id); e.ID == gameID && i >= 0 {
			l.settings.Mods[e.Dir] = slices.Delete(active, i, i+1)
		}
	}
	delete(l.settings.Versions, versionKey(gameID, id))
	return l.save()
}

// removeOfficial deletes the folder of a downloaded mod, if there is one. The caller holds the lock.
func (l *Library) removeOfficial(gameID, id string) error {
	mods, err := mod.List(l.officialDir(gameID))
	if err != nil {
		return err
	}
	i := slices.IndexFunc(mods, func(m mod.Mod) bool { return m.ID == id })
	if i < 0 {
		return nil
	}
	if slices.ContainsFunc(l.games, func(e *entry) bool { return e.ID == gameID && e.running }) {
		return ErrInUse
	}
	return os.RemoveAll(mods[i].Dir)
}

func (l *Library) officialDir(gameID string) string {
	return filepath.Join(l.dir, officialMods, gameID)
}

func versionKey(gameID, id string) string { return gameID + "/" + id }
