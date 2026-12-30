package library

import (
	"archive/zip"
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"
)

// modsURL is the repository as a ZIP file.
const modsURL = "https://codeload.github.com/SKevo18/idlemod/zip/refs/heads/master"

// DownloadMods replaces the official mods with the ones from the repository.
func (l *Library) DownloadMods(ctx context.Context) error { return l.downloadMods(ctx, modsURL) }

func (l *Library) downloadMods(ctx context.Context, url string) (err error) {
	temp, err := os.MkdirTemp(l.dir, "download-")
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, os.RemoveAll(temp)) }()

	file := filepath.Join(temp, "mods.zip")
	if err := fetch(ctx, url, file); err != nil {
		return fmt.Errorf("download the mods: %w", err)
	}
	unpacked := filepath.Join(temp, "mods")
	if err := unzipMods(file, unpacked); err != nil {
		return fmt.Errorf("unpack the mods: %w", err)
	}

	l.mu.Lock()
	defer l.mu.Unlock()
	target := filepath.Join(l.dir, officialMods)
	if err := os.RemoveAll(target); err != nil {
		return err
	}
	return os.Rename(unpacked, target)
}

func fetch(ctx context.Context, url, file string) (err error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return errors.New(response.Status)
	}
	f, err := os.Create(file)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, f.Close()) }()
	_, err = io.Copy(f, response.Body)
	return err
}

// unzipMods writes the folder mods of the repository into a folder.
func unzipMods(file, dir string) error {
	z, err := zip.OpenReader(file)
	if err != nil {
		return err
	}
	defer z.Close()
	if err := os.Mkdir(dir, 0o755); err != nil {
		return err
	}
	// A name in the ZIP file must not lead out of the folder.
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	defer root.Close()

	found := false
	for _, f := range z.File {
		// The ZIP file has everything in a folder with the name of the branch.
		_, inRepository, _ := strings.Cut(f.Name, "/")
		name, ok := strings.CutPrefix(inRepository, "mods/")
		if !ok || name == "" || f.FileInfo().IsDir() {
			continue
		}
		found = true
		if err := unzipFile(root, f, name); err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
	}
	if !found {
		return errors.New("there are no mods in the download")
	}
	return nil
}

func unzipFile(root *os.Root, f *zip.File, name string) error {
	if err := root.MkdirAll(path.Dir(name), 0o755); err != nil {
		return err
	}
	r, err := f.Open()
	if err != nil {
		return err
	}
	defer r.Close()
	w, err := root.Create(name)
	if err != nil {
		return err
	}
	_, err = io.Copy(w, r)
	return errors.Join(err, w.Close())
}
