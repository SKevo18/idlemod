// Command app is the mod loader with a window.
package main

import (
	"embed"
	"log"
	"os"
	"path/filepath"

	"github.com/SKevo18/idlemod/internal/library"
	"github.com/wailsapp/wails/v3/pkg/application"
)

//go:embed all:frontend/dist
var assets embed.FS

// changedEvent tells the frontend to load the state again.
const changedEvent = "changed"

func init() { application.RegisterEvent[application.Void](changedEvent) }

func main() {
	service := &App{}
	var window *application.WebviewWindow
	app := application.New(application.Options{
		Name:        "Idlemod",
		Description: "Mod loader for the Moorhuhn games",
		Services:    []application.Service{application.NewService(service)},
		Assets:      application.AssetOptions{Handler: application.AssetFileServerFS(assets)},
		Mac:         application.MacOptions{ApplicationShouldTerminateAfterLastWindowClosed: true},
		SingleInstance: &application.SingleInstanceOptions{
			UniqueID: "ac.svit.idlemod",
			OnSecondInstanceLaunch: func(application.SecondInstanceData) {
				window.Restore()
				window.Focus()
			},
		},
	})
	service.app = app
	service.library, service.err = openLibrary(func() { app.Event.Emit(changedEvent) })

	window = app.Window.NewWithOptions(application.WebviewWindowOptions{
		Title:     "Idlemod",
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

// openLibrary opens the library in IDLEMOD_DIR or in the settings folder of the user.
func openLibrary(changed func()) (*library.Library, error) {
	dir := os.Getenv("IDLEMOD_DIR")
	if dir == "" {
		config, err := os.UserConfigDir()
		if err != nil {
			return nil, err
		}
		dir = filepath.Join(config, "idlemod")
	}
	return library.Open(dir, changed)
}
