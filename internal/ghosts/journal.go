package ghosts

import (
	"bytes"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io/fs"
	"os"
)

// A journal is a file that only grows, with a line of JSON for each change.
type journal struct {
	file *os.File
	size int64
}

// openJournal gives each line of a file to a function and opens the file for more. A missing file is empty.
func openJournal(path string, read func(line []byte) error) (*journal, error) {
	content, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	// The server can stop in the middle of a line. Its change was never confirmed to anybody.
	whole := content[:bytes.LastIndexByte(content, '\n')+1]
	number := 0
	for line := range bytes.Lines(whole) {
		number++
		if err := read(line); err != nil {
			return nil, fmt.Errorf("read line %d of %s: %w", number, path, err)
		}
	}
	// Without O_APPEND, because Windows cannot shorten a file that is open for appending.
	file, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY, 0o600)
	if err != nil {
		return nil, err
	}
	j := &journal{file, int64(len(whole))}
	if err := file.Truncate(j.size); err != nil {
		return nil, errors.Join(err, file.Close())
	}
	return j, nil
}

// add writes a line. After an error the file is as before.
func (j *journal) add(value any) error {
	line, err := json.Marshal(value)
	if err != nil {
		return err
	}
	n, err := j.file.WriteAt(append(line, '\n'), j.size)
	if err != nil {
		return errors.Join(err, j.file.Truncate(j.size))
	}
	j.size += int64(n)
	return nil
}
