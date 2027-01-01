// Package cleantext makes texts of strangers fit to show.
package cleantext

import (
	"strings"
	"unicode"
)

// Line returns a text as one line without letters that cannot be shown. It cuts the text to a number of letters. The
// result can be empty.
func Line(text string, maxLetters int) string {
	text = strings.Map(func(r rune) rune {
		if r == unicode.ReplacementChar || !unicode.IsPrint(r) && !unicode.IsSpace(r) {
			return -1
		}
		return r
	}, text)
	letters := []rune(strings.Join(strings.Fields(text), " "))
	return strings.TrimSpace(string(letters[:min(len(letters), maxLetters)]))
}
