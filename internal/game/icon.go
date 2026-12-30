package game

import (
	"debug/pe"
	"encoding/base64"
	"encoding/binary"
	"errors"
)

const (
	resourceIcon      = 3
	resourceGroupIcon = 14
)

var errNoIcon = errors.New("the exe has no icon")

// Icon returns the best icon of an exe as a data URL.
func Icon(exe string) (string, error) {
	f, err := pe.Open(exe)
	if err != nil {
		return "", err
	}
	defer f.Close()
	section := f.Section(".rsrc")
	if section == nil {
		return "", errNoIcon
	}
	data, err := section.Data()
	if err != nil {
		return "", err
	}
	r := resources{data, section.VirtualAddress}

	group := r.first(resourceGroupIcon)
	if len(group) < 6 {
		return "", errNoIcon
	}
	// The group has 14 bytes for each size of the icon, with the number of the image at the end.
	var best []byte
	bestScore := -1
	for i := range int(binary.LittleEndian.Uint16(group[4:])) {
		if 6+14*(i+1) > len(group) {
			break
		}
		g := group[6+14*i:][:14]
		width := int(g[0])
		if width == 0 {
			width = 256
		}
		if score := width<<8 + int(binary.LittleEndian.Uint16(g[6:])); score > bestScore {
			best, bestScore = g, score
		}
	}
	if best == nil {
		return "", errNoIcon
	}
	image := r.byID(resourceIcon, uint32(binary.LittleEndian.Uint16(best[12:])))
	if image == nil {
		return "", errNoIcon
	}

	// An ICO file with this one image. Its entry is the one of the group with an offset instead of the number.
	ico := []byte{0, 0, 1, 0, 1, 0}
	ico = append(ico, best[:12]...)
	ico = binary.LittleEndian.AppendUint32(ico, 22)
	ico = append(ico, image...)
	return "data:image/x-icon;base64," + base64.StdEncoding.EncodeToString(ico), nil
}

// resources reads the resource section of an exe. It is a tree with the levels type, ID and language.
type resources struct {
	data    []byte
	address uint32
}

type resourceEntry struct{ id, target uint32 }

// isFolder marks targets that are another level of the tree.
const isFolder = 1 << 31

func (r resources) entries(offset uint32) []resourceEntry {
	if uint64(offset)+16 > uint64(len(r.data)) {
		return nil
	}
	head := r.data[offset:]
	count := int(binary.LittleEndian.Uint16(head[12:])) + int(binary.LittleEndian.Uint16(head[14:]))
	var entries []resourceEntry
	for i := range count {
		if 16+8*(i+1) > len(head) {
			break
		}
		e := head[16+8*i:]
		entries = append(entries, resourceEntry{binary.LittleEndian.Uint32(e), binary.LittleEndian.Uint32(e[4:])})
	}
	return entries
}

func (r resources) ofType(kind uint32) []resourceEntry {
	for _, e := range r.entries(0) {
		if e.id == kind && e.target&isFolder != 0 {
			return r.entries(e.target &^ isFolder)
		}
	}
	return nil
}

func (r resources) first(kind uint32) []byte {
	for _, e := range r.ofType(kind) {
		return r.content(e.target)
	}
	return nil
}

func (r resources) byID(kind, id uint32) []byte {
	for _, e := range r.ofType(kind) {
		if e.id == id {
			return r.content(e.target)
		}
	}
	return nil
}

// content returns the resource in its first language.
func (r resources) content(target uint32) []byte {
	for range 2 {
		if target&isFolder == 0 {
			break
		}
		languages := r.entries(target &^ isFolder)
		if len(languages) == 0 {
			return nil
		}
		target = languages[0].target
	}
	if uint64(target)+8 > uint64(len(r.data)) {
		return nil
	}
	start := uint64(binary.LittleEndian.Uint32(r.data[target:])) - uint64(r.address)
	size := uint64(binary.LittleEndian.Uint32(r.data[target+4:]))
	if start > uint64(len(r.data)) || size > uint64(len(r.data))-start {
		return nil
	}
	return r.data[start:][:size]
}
