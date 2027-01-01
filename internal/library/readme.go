package library

import (
	"bytes"
	"context"
	"fmt"
	"net/url"

	"github.com/yuin/goldmark"
	"github.com/yuin/goldmark/ast"
	"github.com/yuin/goldmark/extension"
	"github.com/yuin/goldmark/text"
	"github.com/yuin/goldmark/util"

	"github.com/moorhuhn-os/restomod/internal/mod"
)

// website is where the files of the official mods are. Relative links in a README lead there.
const website = "https://github.com/moorhuhn-os/restomod/blob/master/mods/"

// markdown leaves out raw HTML and dangerous links, which is important. A script in the window could call all functions
// of the app, and the mods of the user come from strangers.
var markdown = goldmark.New(goldmark.WithExtensions(extension.GFM))

// Readme returns the README of a mod as HTML, without what the list of mods already shows.
func (l *Library) Readme(ctx context.Context, gameID, id string) (string, error) {
	readme, err := l.modFile(gameID, id, mod.ReadmeFile)
	if err != nil {
		return "", err
	}
	if readme == nil {
		l.mu.Lock()
		commit, m := l.catalog.Commit, l.catalog.find(gameID, id)
		l.mu.Unlock()
		if m == nil || !m.Mod.Readme {
			return "", ErrNoMod
		}
		if readme, err = l.repository.read(ctx, l.repository.fileURL(commit, m, mod.ReadmeFile), ""); err != nil {
			return "", fmt.Errorf("readme of %s: %w", m.Mod.Title, err)
		}
	}
	return renderReadme(mod.Body(string(readme)), website+url.PathEscape(gameID)+"/"+url.PathEscape(id)+"/")
}

// renderReadme turns Markdown into HTML. Relative links start at the address base. Only links to websites stay, and
// pictures become their text, because they would tell a stranger who reads this.
func renderReadme(readme, base string) (string, error) {
	address, err := url.Parse(base)
	if err != nil {
		return "", err
	}
	source := []byte(readme)
	document := markdown.Parser().Parse(text.NewReader(source))
	var links []ast.Node
	err = ast.Walk(document, func(n ast.Node, entering bool) (ast.WalkStatus, error) {
		switch n.(type) {
		case *ast.Link, *ast.AutoLink, *ast.Image:
			if entering {
				links = append(links, n)
			}
		}
		return ast.WalkContinue, nil
	})
	if err != nil {
		return "", err
	}
	for _, n := range links {
		switch n := n.(type) {
		case *ast.Link:
			if target, err := address.Parse(string(util.URLEscape(n.Destination, true))); err == nil && isWebsite(target) {
				n.Destination = []byte(target.String())
				n.Title = n.Destination // the window has no other place that shows where a link leads
			} else {
				unwrap(n)
			}
		case *ast.AutoLink:
			if target, err := url.Parse(string(n.URL(source))); err != nil || !isWebsite(target) {
				n.Parent().ReplaceChild(n.Parent(), n, ast.NewString(n.Label(source)))
			}
		case *ast.Image:
			unwrap(n)
		}
	}
	var html bytes.Buffer
	err = markdown.Renderer().Render(&html, source, document)
	return html.String(), err
}

func isWebsite(u *url.URL) bool { return (u.Scheme == "https" || u.Scheme == "http") && u.Host != "" }

// unwrap replaces a part of the text with what is in it.
func unwrap(n ast.Node) {
	parent := n.Parent()
	for child := n.FirstChild(); child != nil; child = n.FirstChild() {
		parent.InsertBefore(parent, n, child)
	}
	parent.RemoveChild(parent, n)
}
