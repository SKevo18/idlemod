package archive

import (
	"encoding/binary"
	"fmt"
	"os"
	"testing"
)

func TestBlockChecksum(t *testing.T) {
	a := create(t, BlockX, map[string]string{"a.bin": "12345", "b.bin": "6"})
	path := write(t, must(a.Replace(files(map[string]string{"a.bin": "changed", "c.bin": "new"}))))
	content := must(os.ReadFile(path))
	var sum uint32
	for i := int(binary.LittleEndian.Uint32(content[0x30:])); i < len(content)-4; i += 4 {
		sum += binary.LittleEndian.Uint32(content[i:])
	}
	if got := binary.LittleEndian.Uint32(content[len(content)-4:]); got != sum {
		t.Errorf("the checksum is %x; want %x", got, sum)
	}
}

// The games read the index into a buffer of a fixed size, and a file without content ends their search.
func TestBlockLimits(t *testing.T) {
	contents := map[string]string{}
	for i := range 148 {
		contents[fmt.Sprint(i)] = "x"
	}
	a := create(t, BlockWinter, contents)
	if _, err := a.Replace(files(map[string]string{"0": "y"})); err != nil {
		t.Errorf("a full index cannot change: %v", err)
	}
	if _, err := a.Replace(files(map[string]string{"new": "x"})); err == nil {
		t.Error("the index gets longer than what the game reads")
	}
	if _, err := a.Replace(files(map[string]string{"0": ""})); err == nil {
		t.Error("an empty file is accepted")
	}
}
