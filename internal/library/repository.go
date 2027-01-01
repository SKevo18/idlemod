package library

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path"
	"slices"
	"strings"

	"golang.org/x/sync/errgroup"

	"github.com/moorhuhn-os/restomod/internal/mod"
)

// A repository is where the official mods come from.
type repository struct {
	api string // the repository in the API of GitHub, which allows 60 requests per hour
	raw string // its single files, without such a limit
}

var github = repository{
	api: "https://api.github.com/repos/moorhuhn-os/restomod",
	raw: "https://raw.githubusercontent.com/moorhuhn-os/restomod",
}

// maxRequests is how many files are downloaded at the same time.
const maxRequests = 8

// catalogFormat changes when the app reads more from the repository than before. A list in an older format is no use.
const catalogFormat = 3

// A catalog lists the official mods of one commit.
type catalog struct {
	Format int           `json:"format"`
	Commit string        `json:"commit"`
	Mods   []officialMod `json:"mods"`
}

// An officialMod is a mod in the repository. The Dir of its Mod is empty, and its Icon is the hash of the file in Git.
type officialMod struct {
	Mod     mod.Mod  `json:"mod"`
	Game    string   `json:"game"`
	Version string   `json:"version"` // the hash of its folder in Git
	Size    int64    `json:"size"`
	Files   []string `json:"files"` // paths inside the mod
}

// find returns an official mod, or nil.
func (c catalog) find(gameID, id string) *officialMod {
	i := slices.IndexFunc(c.Mods, func(m officialMod) bool { return m.Game == gameID && m.Mod.ID == id })
	if i < 0 {
		return nil
	}
	return &c.Mods[i]
}

// catalog gets the list of mods. It takes what did not change from the old list.
func (r repository) catalog(ctx context.Context, old catalog) (catalog, error) {
	commit, err := r.read(ctx, r.api+"/commits/master", "application/vnd.github.sha")
	if err != nil {
		return catalog{}, err
	}
	c := catalog{Format: catalogFormat, Commit: string(commit)}
	if c.Commit == old.Commit {
		return old, nil
	}
	data, err := r.read(ctx, r.api+"/git/trees/"+c.Commit+":mods?recursive=1", "application/vnd.github+json")
	if err != nil {
		return catalog{}, err
	}
	if c.Mods, err = parseTree(data); err != nil {
		return catalog{}, err
	}

	group, ctx := errgroup.WithContext(ctx)
	group.SetLimit(maxRequests)
	for i := range c.Mods {
		m := &c.Mods[i]
		if known := old.find(m.Game, m.Mod.ID); known != nil && known.Version == m.Version {
			m.Mod = known.Mod
			continue
		}
		if !m.Mod.Readme {
			continue
		}
		group.Go(func() error {
			readme, err := r.read(ctx, r.fileURL(c.Commit, m, mod.ReadmeFile), "")
			m.Mod.Describe(string(readme))
			return err
		})
	}
	return c, group.Wait()
}

// parseTree finds the mods in a list of files from GitHub. A mod is a folder in the folder of its game.
func parseTree(data []byte) ([]officialMod, error) {
	var list struct {
		Truncated bool `json:"truncated"`
		Tree      []struct {
			Path string `json:"path"`
			Type string `json:"type"`
			SHA  string `json:"sha"`
			Size int64  `json:"size"`
		} `json:"tree"`
	}
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, err
	}
	if list.Truncated {
		return nil, errors.New("GitHub did not list all files")
	}
	c := catalog{Mods: []officialMod{}}
	for _, entry := range list.Tree {
		parts := strings.SplitN(entry.Path, "/", 3)
		switch {
		case len(parts) == 2 && entry.Type == "tree":
			c.Mods = append(c.Mods, officialMod{Game: parts[0], Version: entry.SHA, Mod: mod.Mod{ID: parts[1], Title: parts[1]}})
		case len(parts) == 3 && entry.Type == "blob":
			// Git lists a folder before its files.
			m := c.find(parts[0], parts[1])
			if m == nil {
				return nil, fmt.Errorf("%s is not in a mod", entry.Path)
			}
			m.Files = append(m.Files, parts[2])
			m.Size += entry.Size
			switch parts[2] {
			case mod.ReadmeFile:
				m.Mod.Readme = true
			case mod.ScriptFile:
				m.Mod.Script = true
			case mod.IconFile:
				m.Mod.Icon = entry.SHA
			}
		}
	}
	return c.Mods, nil
}

// download writes the files of a mod into a folder.
func (r repository) download(ctx context.Context, commit string, m *officialMod, dir string) error {
	// A path from the list must not lead out of the folder.
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	defer root.Close()
	group, ctx := errgroup.WithContext(ctx)
	group.SetLimit(maxRequests)
	for _, file := range m.Files {
		group.Go(func() error {
			if err := r.save(ctx, r.fileURL(commit, m, file), root, file); err != nil {
				return fmt.Errorf("%s: %w", file, err)
			}
			return nil
		})
	}
	return group.Wait()
}

func (r repository) save(ctx context.Context, address string, root *os.Root, file string) error {
	body, err := r.open(ctx, address, "")
	if err != nil {
		return err
	}
	defer body.Close()
	if err := root.MkdirAll(path.Dir(file), 0o755); err != nil {
		return err
	}
	f, err := root.Create(file)
	if err != nil {
		return err
	}
	_, err = io.Copy(f, body)
	return errors.Join(err, f.Close())
}

func (r repository) fileURL(commit string, m *officialMod, file string) string {
	name := url.URL{Path: "/" + path.Join(commit, "mods", m.Game, m.Mod.ID) + "/" + file}
	return r.raw + name.EscapedPath()
}

func (r repository) read(ctx context.Context, address, accept string) ([]byte, error) {
	body, err := r.open(ctx, address, accept)
	if err != nil {
		return nil, err
	}
	defer body.Close()
	return io.ReadAll(body)
}

func (r repository) open(ctx context.Context, address, accept string) (io.ReadCloser, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, err
	}
	if accept != "" {
		request.Header.Set("Accept", accept)
	}
	response, err := http.DefaultClient.Do(request)
	if failure, ok := errors.AsType[*url.Error](err); ok {
		return nil, fmt.Errorf("GitHub cannot be reached (%w)", failure.Err) // without the long address
	}
	if err != nil {
		return nil, err
	}
	if response.StatusCode == http.StatusOK {
		return response.Body, nil
	}
	response.Body.Close()
	if response.Header.Get("X-RateLimit-Remaining") == "0" {
		return nil, errors.New("GitHub allows no more requests from your network for now, try again in an hour")
	}
	return nil, errors.New(response.Status)
}
