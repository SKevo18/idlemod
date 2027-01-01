package mod

import (
	"bytes"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
)

// A patch changes some lines of a file. The format is described at https://github.com/SKevo18/gopatch.
//
//	@ + data/karts.txt 10 0 true
//	new content of line 10
//
// The header has the action (+ or -), the file, the first and the last line, and whether the content overwrites the
// lines or goes in front of them. The last line 0 means the first line. The numbers always count the lines of the
// original file, whatever other patches do to it. Empty lines, lines that start with # and lines below a header with -
// are ignored.
type patch struct {
	file      string
	from, to  int
	overwrite bool
	removes   bool // the header has a -
	content   []string
}

func (p patch) equals(other patch) bool {
	return p.file == other.file && p.from == other.from && p.to == other.to && p.overwrite == other.overwrite &&
		slices.Equal(p.content, other.content)
}

func parsePatches(data []byte) ([]patch, error) {
	var patches []patch
	number := 0
	for line := range strings.Lines(string(data)) {
		number++
		line = strings.TrimRight(line, "\r\n")
		if line == "" || line[0] == '#' {
			continue
		}
		if line[0] != '@' {
			if len(patches) == 0 {
				return nil, fmt.Errorf("line %d: content without a header", number)
			}
			if last := &patches[len(patches)-1]; !last.removes {
				last.content = append(last.content, line)
			}
			continue
		}
		p, err := parseHeader(line)
		if err != nil {
			return nil, fmt.Errorf("line %d: %w", number, err)
		}
		patches = append(patches, p)
	}
	return patches, nil
}

func parseHeader(line string) (patch, error) {
	fields := strings.Fields(line)
	if len(fields) < 6 || fields[0] != "@" || (fields[1] != "+" && fields[1] != "-") {
		return patch{}, fmt.Errorf("invalid header %q", line)
	}
	numbers := fields[len(fields)-3:]
	from, errFrom := strconv.Atoi(numbers[0])
	to, errTo := strconv.Atoi(numbers[1])
	overwrite, errOverwrite := strconv.ParseBool(numbers[2])
	if err := errors.Join(errFrom, errTo, errOverwrite); err != nil {
		return patch{}, fmt.Errorf("invalid header %q: %w", line, err)
	}
	if to == 0 {
		to = from
	}
	return patch{
		file:      strings.ReplaceAll(strings.Join(fields[2:len(fields)-3], " "), `\`, "/"),
		from:      from,
		to:        to,
		overwrite: overwrite,
		removes:   fields[1] == "-",
	}, nil
}

// A text is a file while patches change it.
type text struct {
	lines []textLine
	end   string // the carriage return of files with Windows line ends
}

// A textLine is what became of one line of the original file. It can be several lines or none.
type textLine struct {
	content []string
	mod     string // the last mod that overwrote it
}

func newText(data []byte) *text {
	t := &text{}
	if bytes.Contains(data, []byte("\r\n")) {
		t.end = "\r"
	}
	for line := range strings.SplitSeq(string(data), "\n") {
		t.lines = append(t.lines, textLine{content: []string{line}})
	}
	return t
}

func (t *text) bytes() []byte {
	var lines []string
	for _, l := range t.lines {
		lines = append(lines, l.content...)
	}
	return []byte(strings.Join(lines, "\n"))
}

// apply changes the text and returns the mods whose changes it overwrote.
func (t *text) apply(p patch, mod string) ([]string, error) {
	if p.from < 1 || p.to < p.from || p.to > len(t.lines) {
		return nil, fmt.Errorf("lines %d to %d are not in %s, which has %d lines", p.from, p.to, p.file, len(t.lines))
	}
	content := make([]string, len(p.content))
	for i, line := range p.content {
		content[i] = line + t.end
	}
	if len(content) > 0 && !p.overwrite {
		first := &t.lines[p.from-1]
		first.content = slices.Concat(content, first.content)
		return nil, nil
	}

	var over []string
	set := func(i int, content []string) {
		for i >= len(t.lines) {
			t.lines = append(t.lines, textLine{})
		}
		if last := t.lines[i].mod; last != "" && last != mod && !slices.Contains(over, last) {
			over = append(over, last)
		}
		t.lines[i] = textLine{content, mod}
	}
	switch {
	case len(content) > 0:
		for i := range content {
			set(p.from-1+i, content[i:i+1])
		}
	case p.overwrite:
		for i := p.from - 1; i < p.to; i++ {
			set(i, nil)
		}
	default:
		for i := p.from - 1; i < p.to; i++ {
			set(i, []string{t.end})
		}
	}
	return over, nil
}
