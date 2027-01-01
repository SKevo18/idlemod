package main

import (
	"context"
	"net/http"
	"runtime"

	"github.com/moorhuhn-os/restomod/internal/launch"
	"github.com/moorhuhn-os/restomod/internal/library"
	"github.com/moorhuhn-os/restomod/internal/mod"
	"github.com/wailsapp/wails/v3/pkg/application"
)

// App has the functions that the frontend calls.
type App struct {
	app     *application.App
	window  *application.WebviewWindow
	library *library.Library
	err     error // why there is no library
}

// State is everything that the window shows.
type State struct {
	Games     []library.Game `json:"games"`
	Wine      launch.Wine    `json:"wine"`
	NeedsWine bool           `json:"needsWine"` // false on Windows
}

// State returns the current state.
func (a *App) State() (State, error) {
	if a.err != nil {
		return State{}, a.err
	}
	games, err := a.library.Games()
	return State{games, a.library.Wine(), runtime.GOOS != "windows"}, err
}

// Scan searches the computer for games.
func (a *App) Scan() (State, error) {
	if a.err != nil {
		return State{}, a.err
	}
	a.library.Scan()
	return a.State()
}

// AddFolder lets the user choose a folder with games.
func (a *App) AddFolder() (State, error) {
	dir, err := a.app.Dialog.OpenFile().
		SetTitle("Choose a folder with games").
		CanChooseDirectories(true).
		CanChooseFiles(false).
		PromptForSingleSelection()
	if err != nil {
		return State{}, err
	}
	if dir != "" {
		if err := a.library.AddFolder(dir); err != nil {
			return State{}, err
		}
	}
	return a.State()
}

// ShowGameMenu opens the context menu of a game at a point of the window.
func (a *App) ShowGameMenu(dir string, x, y int) {
	a.window.OpenContextMenu(&application.ContextMenuData{Id: gameMenu, X: x, Y: y, Data: dir})
}

// RemoveGame forgets a game and deletes its mods, but not the game itself.
func (a *App) RemoveGame(dir string) (State, error) {
	if err := a.library.RemoveGame(dir); err != nil {
		return State{}, err
	}
	return a.State()
}

// RefreshMods gets the current list of official mods.
func (a *App) RefreshMods(ctx context.Context) (State, error) {
	if a.err != nil {
		return State{}, a.err
	}
	if err := a.library.RefreshMods(ctx); err != nil {
		return State{}, err
	}
	return a.State()
}

// DownloadMod gets an official mod, or its new version.
func (a *App) DownloadMod(ctx context.Context, gameID, id string) (State, error) {
	if err := a.library.DownloadMod(ctx, gameID, id); err != nil {
		return State{}, err
	}
	return a.State()
}

// RemoveMod deletes a downloaded official mod.
func (a *App) RemoveMod(gameID, id string) (State, error) {
	if err := a.library.RemoveMod(gameID, id); err != nil {
		return State{}, err
	}
	return a.State()
}

// modIcon answers with the picture of a mod. Its address changes together with the picture.
func (a *App) modIcon(w http.ResponseWriter, r *http.Request) {
	icon, err := a.library.Icon(r.Context(), r.PathValue("game"), r.PathValue("mod"))
	if err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	w.Header().Set("Content-Type", "image/png")
	w.Header().Set("Cache-Control", "max-age=31536000, immutable")
	w.Write(icon)
}

// Readme returns the README of a mod as HTML.
func (a *App) Readme(ctx context.Context, gameID, id string) (string, error) {
	return a.library.Readme(ctx, gameID, id)
}

// SetMods sets the active mods of a game in their order.
func (a *App) SetMods(dir string, ids []string) error { return a.library.SetMods(dir, ids) }

// SetValues sets the values of the settings of a mod. What is left out gets the value of the game.
func (a *App) SetValues(dir, modID string, values map[string]any) error {
	return a.library.SetValues(dir, modID, values)
}

// Check returns the changes that later mods replace. It fails if the mods do not fit the game.
func (a *App) Check(dir string, ids []string) ([]mod.Conflict, error) {
	return a.library.Check(dir, ids)
}

// ChooseWine lets the user choose a Wine program or an app with one. It returns an empty path if the user cancels.
func (a *App) ChooseWine() (string, error) {
	return a.app.Dialog.OpenFile().SetTitle("Choose a Wine program").PromptForSingleSelection()
}

// ChoosePrefix lets the user choose a Wine prefix. It returns an empty path if the user cancels.
func (a *App) ChoosePrefix() (string, error) {
	return a.app.Dialog.OpenFile().
		SetTitle("Choose a Wine prefix").
		CanChooseDirectories(true).
		CanChooseFiles(false).
		ShowHiddenFiles(true).
		PromptForSingleSelection()
}

// SetWine chooses the Wine that starts all games, or none.
func (a *App) SetWine(program, prefix string) (State, error) {
	if err := a.library.SetWine(program, prefix); err != nil {
		return State{}, err
	}
	return a.State()
}

// Play starts a game with its active mods.
func (a *App) Play(dir string) (State, error) {
	if err := a.library.Play(dir); err != nil {
		return State{}, err
	}
	return a.State()
}

// OpenModsFolder shows the folder for the user's own mods of a game.
func (a *App) OpenModsFolder(gameID string) error {
	dir, err := a.library.ModsFolder(gameID)
	if err != nil {
		return err
	}
	return a.app.Env.OpenFileManager(dir, false)
}
