package library

import (
	"bytes"
	"crypto/sha1"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/moorhuhn-os/restomod/internal/mod"
)

// identify sets the version of the official mods, and whether somebody has changed their files. The caller holds the
// lock.
func (l *Library) identify(gameID string, mods []mod.Mod) error {
	for i := range mods {
		m := &mods[i]
		if filepath.Dir(m.Dir) != l.officialDir(gameID) {
			continue
		}
		hash, err := treeHash(m.Dir)
		if err != nil {
			return err
		}
		m.Version = l.settings.Versions[versionKey(gameID, m.ID)]
		m.Edited = fmt.Sprintf("%x", hash) != m.Version
	}
	return nil
}

// treeHash returns the hash that Git has for a folder without executable files. It leaves out files with a leading dot,
// because macOS puts them into folders that the user opens.
func treeHash(dir string) ([sha1.Size]byte, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return [sha1.Size]byte{}, err
	}
	// Git sorts a folder as if its name had a slash at the end.
	sortName := func(e os.DirEntry) string {
		if e.IsDir() {
			return e.Name() + "/"
		}
		return e.Name()
	}
	slices.SortFunc(entries, func(a, b os.DirEntry) int { return strings.Compare(sortName(a), sortName(b)) })
	var tree bytes.Buffer
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), ".") {
			continue
		}
		path, mode := filepath.Join(dir, e.Name()), "100644"
		var hash [sha1.Size]byte
		if e.IsDir() {
			mode = "40000"
			hash, err = treeHash(path)
		} else {
			hash, err = fileHash(path)
		}
		if err != nil {
			return hash, err
		}
		fmt.Fprintf(&tree, "%s %s\x00%s", mode, e.Name(), hash[:])
	}
	return gitHash("tree", tree.Bytes()), nil
}

func fileHash(path string) ([sha1.Size]byte, error) {
	content, err := os.ReadFile(path)
	return gitHash("blob", content), err
}

func gitHash(kind string, content []byte) [sha1.Size]byte {
	return sha1.Sum(append(fmt.Appendf(nil, "%s %d\x00", kind, len(content)), content...))
}
