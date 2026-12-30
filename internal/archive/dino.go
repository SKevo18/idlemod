package archive

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
)

// dinoArchives are the archives in the data folder of Dino and Aliens. The other files there are plain files.
//
// Every file in such an archive has its name with a null byte, its size and its bytes, XORed with the name.
var dinoArchives = []string{
	"animations.dat",
	"geomobjs.dat",
	"characters.dat",
	"texts.dat",
	"textures.dat",
	"levels/demos.dat",
	"levels/levels.dat",
	"levels/preview.dat",
}

// UnpackDino copies the data folder of Dino and Aliens. Every archive becomes a folder with the archive's name.
func UnpackDino(data, dir string) error {
	return convertDino(data, dir, func(root *os.Root, name string) error {
		packed, err := os.ReadFile(filepath.Join(data, filepath.FromSlash(name)))
		if err != nil {
			return err
		}
		for len(packed) > 0 {
			fileName, rest, ok := bytes.Cut(packed, []byte{0})
			if !ok || len(fileName) == 0 || len(rest) < 4 {
				return errors.New("damaged archive")
			}
			size := int64(binary.LittleEndian.Uint32(rest))
			if rest = rest[4:]; size > int64(len(rest)) {
				return errors.New("damaged archive")
			}
			content := rest[:size]
			xorName(content, fileName)
			if err := writeIn(root, path.Join(name, string(fileName)), content); err != nil {
				return err
			}
			packed = rest[size:]
		}
		return nil
	})
}

// PackDino is the reverse of [UnpackDino].
func PackDino(dir, data string) error {
	return convertDino(dir, data, func(root *os.Root, name string) error {
		files, err := os.ReadDir(filepath.Join(dir, filepath.FromSlash(name)))
		if err != nil {
			return err
		}
		var packed []byte
		for _, f := range files {
			if f.Name() == ".DS_Store" {
				continue
			}
			content, err := os.ReadFile(filepath.Join(dir, filepath.FromSlash(name), f.Name()))
			if err != nil {
				return err
			}
			xorName(content, []byte(f.Name()))
			packed = append(packed, f.Name()...)
			packed = append(packed, 0)
			packed = binary.LittleEndian.AppendUint32(packed, uint32(len(content)))
			packed = append(packed, content...)
		}
		return writeIn(root, name, packed)
	})
}

// convertDino copies the plain files and calls convert for every archive that exists.
func convertDino(from, to string, convert func(root *os.Root, name string) error) error {
	if err := os.MkdirAll(to, 0o755); err != nil {
		return err
	}
	root, err := os.OpenRoot(to)
	if err != nil {
		return err
	}
	defer root.Close()

	return filepath.WalkDir(from, func(file string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		relative, err := filepath.Rel(from, file)
		if err != nil {
			return err
		}
		name := filepath.ToSlash(relative)
		if slices.Contains(dinoArchives, name) {
			if err := convert(root, name); err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() || d.Name() == ".DS_Store" {
			return nil
		}
		content, err := os.ReadFile(file)
		if err != nil {
			return err
		}
		return writeIn(root, name, content)
	})
}

func xorName(data, name []byte) {
	for i := range data {
		data[i] ^= name[i%len(name)]
	}
}
