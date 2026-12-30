package launch

import (
	"os/exec"
	"syscall"
)

// hideConsole keeps the launcher from opening a console window. It must not hide the window of the game.
func hideConsole(cmd *exec.Cmd) {
	const createNoWindow = 0x08000000
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: createNoWindow}
}
