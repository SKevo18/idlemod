package archive

import (
	"bytes"
	"crypto/sha256"
	"io"
	"math/rand/v2"
	"os"
	"path"
	"path/filepath"
	"strings"
	"testing"
)

// noise returns bytes that cannot be compressed.
func noise(n int) string {
	data := make([]byte, n)
	rand.NewChaCha8([32]byte{}).Read(data)
	return string(data)
}

// signatures are the first bytes of files with these extensions.
var signatures = map[string]string{
	".wav": "RIFF", ".bmp": "BM", ".jpg": "\xFF\xD8\xFF", ".ttf": "\x00\x01\x00\x00", ".ppm": "P6", ".exe": "MZ",
	".lnk": "SharedTilesets/", ".s3d_actor_run": "shark3d_", ".s3d_modelindiv_run": "shark3d_",
}

func hashFile(t *testing.T, path string) []byte {
	t.Helper()
	f := must(os.Open(path))
	defer f.Close()
	h := sha256.New()
	must(io.Copy(h, f))
	return h.Sum(nil)
}

// The folder build/test/games has copies of real games, which are not in the repository.
func TestRealArchives(t *testing.T) {
	if testing.Short() {
		t.Skip("this reads a gigabyte")
	}
	for _, tt := range []struct {
		path    string
		format  Format
		count   int
		replace string
	}{
		{"Moorhuhnjagd/MOORHUHN.DAT", Jagd, 71, "layer3.raw"},
		{"Moorhuhn 2/moorhuhn2.wtn", Wtn, 110, "gfx/big_hit.bmp"},
		{"Moorhuhn Atlantis/da_data.idx", Atlantis, 1545, "garel_version/Alien/alien_dieW.raw"},
		{"Moorhuhn - Das verbotene Schloss/MH-DvS_language.pack", Shark3D, 6, "exit.tga"},
		{"Moorhuhn - Das verbotene Schloss/MH-DvS.pack", Shark3D, 10194, "sound/gun_shoot.wav"},
	} {
		t.Run(tt.path, func(t *testing.T) {
			t.Parallel()
			file := filepath.Join("../../build/test/games", filepath.FromSlash(tt.path))
			if _, err := os.Stat(file); err != nil {
				t.Skip("the game is not here")
			}
			a := openArchive(t, file)
			names := a.Names()
			if a.Format != tt.format || len(names) != tt.count {
				t.Errorf("%d files in the format %q; want %d in %q", len(names), a.Format, tt.count, tt.format)
			}
			contents := map[string][32]byte{}
			for _, name := range names {
				content, err := a.ReadFile(name)
				if err != nil {
					t.Fatal(err)
				}
				want := signatures[strings.ToLower(path.Ext(name))]
				if name == "garel_version/GUI/click.wav" {
					want = "" // has samples without a header
				}
				if !bytes.HasPrefix(content, []byte(want)) {
					t.Errorf("%s starts with %q; want %q", name, content[:min(len(content), 8)], want)
				}
				contents[name] = sha256.Sum256(content)
			}

			for _, part := range must(a.Replace(nil)) {
				h := sha256.New()
				must(part.WriteTo(h))
				if !bytes.Equal(h.Sum(nil), hashFile(t, part.Path(file))) {
					t.Errorf("%s changed without a replaced file", part.Path(file))
				}
			}

			changes := map[string]string{tt.replace: "replaced", "zz/new.bin": noise(9000)}
			parts := must(a.Replace(files(changes)))
			var added int64
			for _, part := range parts {
				for _, p := range part.Pieces {
					if !p.FromBase() {
						added += p.Size
					}
				}
			}
			if added > 1<<20 {
				t.Errorf("%d bytes are new", added)
			}
			b := openArchive(t, write(t, parts))
			if got := len(b.Names()); got != tt.count+1 {
				t.Errorf("%d files after the change; want %d", got, tt.count+1)
			}
			for name, content := range changes {
				contents[name] = sha256.Sum256([]byte(content))
			}
			for name, want := range contents {
				if sha256.Sum256(must(b.ReadFile(name))) != want {
					t.Errorf("%s has the wrong content", name)
				}
			}
		})
	}
}
