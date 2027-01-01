// Command app is the mod loader with a window.
package main

import (
	"embed"
	"log"
	"net/http"
	"os"
	"path/filepath"

	"github.com/moorhuhn-os/restomod/internal/library"
	"github.com/wailsapp/wails/v3/pkg/application"
)

//go:embed all:frontend/dist
var assets embed.FS

const (
	// changedEvent tells the frontend to load the state again.
	changedEvent = "changed"
	// removeEvent tells the frontend that the user wants to remove the game in a folder.
	removeEvent = "remove-game"
	// gameMenu is the context menu of a game.
	gameMenu = "game"
)

func init() {
	application.RegisterEvent[application.Void](changedEvent)
	application.RegisterEvent[string](removeEvent)
}

func main() {
	service := &App{}
	files := http.NewServeMux()
	files.Handle("/", application.AssetFileServerFS(assets))
	files.HandleFunc("GET /mod-icons/{game}/{mod}", service.modIcon)
	app := application.New(application.Options{
		Name:        "Restomod",
		Description: "Mod loader for older games",
		Services:    []application.Service{application.NewService(service)},
		Assets:      application.AssetOptions{Handler: files},
		Mac:         application.MacOptions{ApplicationShouldTerminateAfterLastWindowClosed: true},
		SingleInstance: &application.SingleInstanceOptions{
			UniqueID: "ac.svit.restomod",
			OnSecondInstanceLaunch: func(application.SecondInstanceData) {
				service.window.Restore()
				service.window.Focus()
			},
		},
	})
	service.app = app
	service.library, service.err = openLibrary(func() { app.Event.Emit(changedEvent) })

	menu := app.ContextMenu.New()
	menu.Add("Remove from Restomod").OnClick(func(ctx *application.Context) {
		app.Event.Emit(removeEvent, ctx.ContextMenuData())
	})
	app.ContextMenu.Add(gameMenu, menu)

	service.window = app.Window.NewWithOptions(application.WebviewWindowOptions{
		Title:     "Restomod",
		Width:     960,
		Height:    680,
		MinWidth:  680,
		MinHeight: 440,
		Mac:       application.MacWindow{TitleBar: application.MacTitleBarHiddenInset},
		URL:       "/",
	})
	if err := app.Run(); err != nil {
		log.Fatal(err)
	}
}

// openLibrary opens the library in RESTOMOD_DIR or in the settings folder of the user.
func openLibrary(changed func()) (*library.Library, error) {
	dir := os.Getenv("RESTOMOD_DIR")
	if dir == "" {
		config, err := os.UserConfigDir()
		if err != nil {
			return nil, err
		}
		dir = filepath.Join(config, "restomod")
	}
	return library.Open(dir, changed)
}
