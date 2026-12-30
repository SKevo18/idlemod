package library

import (
	"os"
	"path/filepath"
	"runtime"
)

// scanLevels returns how deep the search for games goes. It is less on Windows, because a bottle has far fewer files.
func scanLevels() int {
	if runtime.GOOS == "windows" {
		return 3
	}
	return 5
}

// usualFolders returns the folders where games are normally installed.
func usualFolders() []string {
	if runtime.GOOS == "windows" {
		var folders []string
		for _, variable := range []string{"ProgramFiles", "ProgramFiles(x86)", "ProgramW6432"} {
			if dir := os.Getenv(variable); dir != "" {
				folders = append(folders, dir, filepath.Join(dir, `Steam\steamapps\common`))
			}
		}
		return append(folders, `C:\Games`, `C:\GOG Games`)
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return nil
	}
	var folders []string
	for _, pattern := range []string{
		"Library/Application Support/CrossOver/Bottles/*/drive_c",
		".cxoffice/*/drive_c",
		".wine/drive_c",
		".local/share/wineprefixes/*/drive_c",
	} {
		// The pattern is valid, which is the only error of Glob.
		matches, _ := filepath.Glob(filepath.Join(home, pattern))
		folders = append(folders, matches...)
	}
	return folders
}
