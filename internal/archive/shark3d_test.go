package archive

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"hash/adler32"
	"os"
	"strings"
	"testing"
)

// The game finds an entry by its mark, and reads files that follow each other without the index.
func TestSharkStream(t *testing.T) {
	contents := map[string]string{"B.bin": noise(6000), "a.bin": "a", "c.bin": "c"}
	for i := range 200 {
		contents[fmt.Sprintf("many/%d", i)] = noise(i)
	}
	a := create(t, Shark3D, contents)
	b := openArchive(t, write(t, must(a.Replace(files(map[string]string{"a.bin": "new", "0.bin": "0"})))))

	whole := must(readShark(b.file, b.size, 0, (b.size/sharkBlockSize-1)*sharkPlainSize))
	start, end := binary.BigEndian.Uint64(whole), binary.BigEndian.Uint64(whole[8:])
	index := must(readShark(b.file, b.size, int64(start), int64(end)))
	if got := bytes.Count(index, []byte{sharkMark}); got != len(contents)+1 {
		t.Errorf("the index has %d marks; want %d", got, len(contents)+1)
	}
	last := ""
	for _, e := range b.entries {
		if string(e.raw) <= last {
			t.Errorf("%q is behind %q", e.raw, last)
		}
		last = string(e.raw)
	}

	seen := map[string]bool{}
	for at := uint64(sharkStart); at < start; {
		raw, record, _ := bytes.Cut(must(readShark(b.file, b.size, int64(at), int64(start))), []byte{0})
		if len(raw) == 0 {
			if at+3 != start {
				t.Errorf("the end of the files is at %d; want %d", at, start-3)
			}
			break
		}
		size, n := sharkNumber(record[1:])
		if raw[0] != 1 {
			seen[string(raw)] = true
			e := b.entries[b.byName[strings.ToLower(string(raw))]]
			offset, _, _ := sharkPosition(e.record)
			if want := int64(at) + int64(len(raw)+2+n); offset != want {
				t.Errorf("%s is at %d; want %d", raw, offset, want)
			}
		}
		at += uint64(len(raw)+2+n) + uint64(size)
	}
	if len(seen) != len(b.entries) {
		t.Errorf("%d files follow each other; want %d", len(seen), len(b.entries))
	}
}

func TestSharkNumbers(t *testing.T) {
	for _, v := range []int64{0, 1, 126, 127, 128, 16255, 16256, 16340, 16383, 16384, 1<<31 - 1} {
		data := appendSharkNumber(nil, v)
		if bytes.IndexByte(data, sharkMark) >= 0 {
			t.Errorf("%d is stored as %x, which has the mark of an entry", v, data)
		}
		if got, n := sharkNumber(data); got != v || n != len(data) {
			t.Errorf("sharkNumber(%x) = %d, %d; want %d, %d", data, got, n, v, len(data))
		}
	}
}

func TestSharkChecksum(t *testing.T) {
	data := []byte(noise(sharkPlainSize))
	if got, want := sharkChecksum(data, 1), adler32.Checksum(data); got != want {
		t.Errorf("the checksum is %x; want %x", got, want)
	}
	// The number is split like a checksum, so block 10000h starts with the upper half.
	if got := sharkChecksum(nil, 0x12345); got != 0x12345 {
		t.Errorf("the checksum of nothing is %x; want 12345", got)
	}
}

// openBroken uses an archive in every way and reports whether that works. It must not panic.
func openBroken(t *testing.T, path string, content []byte) bool {
	t.Helper()
	if err := os.WriteFile(path, content, 0o644); err != nil {
		t.Fatal(err)
	}
	a, err := Open(path)
	if err != nil {
		return false
	}
	defer a.Close()
	for _, name := range a.Names() {
		if _, err := a.ReadFile(name); err != nil {
			return false
		}
	}
	_, err = a.Replace(files(map[string]string{"a.bin": "x", "new": "y"}))
	return err == nil
}

func TestReadBroken(t *testing.T) {
	contents := map[string]string{"a.bin": "first", "folder/b.bin": "second"}
	for _, format := range []Format{Jagd, Wtn, Atlantis, Shark3D} {
		path := write(t, must(Create(format, files(contents))))
		whole := must(os.ReadFile(path))
		for at := range whole {
			if format == Shark3D && at > 64 && at < sharkBlockSize {
				continue // not used
			}
			for _, b := range []byte{0, 1, 0x7F, 0x80, 0xFF, whole[at] ^ 0x40} {
				damaged := bytes.Clone(whole)
				damaged[at] = b
				works := openBroken(t, path, damaged)
				// Only this format has a checksum for everything.
				if works && format == Shark3D && at >= sharkBlockSize && b != whole[at] {
					t.Errorf("nobody notices that byte %d is wrong", at)
				}
			}
		}
	}
}
