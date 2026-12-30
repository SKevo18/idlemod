package archive

import (
	"errors"
	"io/fs"
	"os"
	"path"
	"path/filepath"
)

// FilesIn returns the files below a folder, named by their paths with forward slashes.
func FilesIn(dir string) (map[string]File, error) {
	files := map[string]File{}
	err := filepath.WalkDir(dir, func(file string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || d.Name() == ".DS_Store" {
			return err
		}
		name, err := filepath.Rel(dir, file)
		if err != nil {
			return err
		}
		files[filepath.ToSlash(name)] = File{Path: file}
		return nil
	})
	return files, err
}

// Unpack writes all files of the archive below a folder.
func (a *Archive) Unpack(dir string) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	// A name in an archive must not lead out of the folder.
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	for _, name := range a.Names() {
		if err = a.unpackFile(root, name); err != nil {
			break
		}
	}
	return errors.Join(err, root.Close())
}

func (a *Archive) unpackFile(root *os.Root, name string) error {
	content, err := a.ReadFile(name)
	if err != nil {
		return err
	}
	return writeIn(root, name, content)
}

func writeIn(root *os.Root, name string, content []byte) error {
	if err := root.MkdirAll(path.Dir(name), 0o755); err != nil {
		return err
	}
	return root.WriteFile(name, content, 0o644)
}
