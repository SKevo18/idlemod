package archive

import (
	"bytes"
	"encoding/hex"
	"slices"
	"testing"
)

// The bytes are the first two records of Schatz des Pharao and Fluch des Goldes.
func TestDecryptRecord(t *testing.T) {
	links, _ := hex.DecodeString("ff0a5f2a8bb15e090cace5e5b416e349")
	want, _ := hex.DecodeString("000000007b76b204000000008bd1ae04")
	stored := bytes.Clone(links)
	if decryptRecord(links); !bytes.Equal(links, want) {
		t.Errorf("decrypted %x; want %x", links, want)
	}
	if encryptRecord(links); !bytes.Equal(links, stored) {
		t.Errorf("encrypted %x; want %x", links, stored)
	}
	name, _ := hex.DecodeString("87a45ba15ab15ed146b31ee19ac216135c2c6739c13e8f66ed12029a23d2dd0c")
	if decryptRecord(name); string(bytes.TrimRight(name, "\x00")) != "x" {
		t.Errorf("decrypted %x; want x", name)
	}
}

func TestDriveFolders(t *testing.T) {
	a := create(t, DriveFluch, map[string]string{"x/008/a": "1", "x/008/img/b": "2", "x/009/a": "3"})
	b := openArchive(t, write(t, must(a.Replace(files(map[string]string{"X/008/c": "4", "x/010/d": "5"})))))
	want := []string{"x/008/a", "x/008/img/b", "x/008/c", "x/009/a", "x/010/d"}
	if got := b.Names(); !slices.Equal(got, want) {
		t.Errorf("files %q; want %q", got, want)
	}
}
