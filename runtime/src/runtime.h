#pragma once

#include <windows.h>

// Writes an empty text if the buffer is too small.
void to_utf8(const wchar_t *text, char *out, int size);

void log_line(const char *format, ...) __attribute__((format(gnu_printf, 1, 2)));

// Serves modified archives to the game. The game opens its own archive as always, and reads give it the pieces that
// the manifest lists. A piece is a range of the original archive or of the file data.bin next to the manifest.
// The game folder ends with a backslash.
BOOL files_start(const wchar_t *manifest_path, const wchar_t *game_folder);

// The thread that runs the game's entry point. Only this one may use Lua.
extern DWORD main_thread;
