#include <stdio.h>
#include <wchar.h>
#include <windows.h>

#define PATH_CHARS 32768

static int fail(const char *what) {
    fprintf(stderr, "restomod-launch: %s (error %lu)\n", what, GetLastError());
    return 1;
}

// Loads the DLL into the suspended game, before any of the game's own code runs. A remote thread calls
// LoadLibraryW, whose address is the same in every 32-bit process of a session.
static BOOL inject(HANDLE process, const wchar_t *dll) {
    SIZE_T size = (wcslen(dll) + 1) * sizeof *dll;
    void *remote = VirtualAllocEx(process, NULL, size, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!remote || !WriteProcessMemory(process, remote, dll, size, NULL)) return FALSE;

    FARPROC load = GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "LoadLibraryW");
    HANDLE thread = CreateRemoteThread(process, NULL, 0, (LPTHREAD_START_ROUTINE)(void *)load, remote, 0, NULL);
    if (!thread) return FALSE;

    DWORD module = 0;
    BOOL done = WaitForSingleObject(thread, 30000) == WAIT_OBJECT_0 && GetExitCodeThread(thread, &module);
    CloseHandle(thread);
    if (done) VirtualFreeEx(process, remote, 0, MEM_RELEASE);
    return done && module != 0;
}

// Sets a variable for the game to the full path in an option's value.
static BOOL set_path(const wchar_t *variable, const wchar_t *path) {
    static wchar_t full[PATH_CHARS];
    return GetFullPathNameW(path, PATH_CHARS, full, NULL) && SetEnvironmentVariableW(variable, full);
}

int wmain(int argc, wchar_t **argv) {
    static wchar_t game[PATH_CHARS], folder[PATH_CHARS], dll[PATH_CHARS], mods[PATH_CHARS], full[PATH_CHARS];
    for (; argc > 2 && argv[1][0] == L'-'; argc -= 2, argv += 2) {
        const wchar_t *variable = !wcscmp(argv[1], L"--files") ? L"RESTOMOD_FILES"
                                  : !wcscmp(argv[1], L"--log") ? L"RESTOMOD_LOG"
                                  : !wcscmp(argv[1], L"--settings") ? L"RESTOMOD_SETTINGS" : NULL;
        if (!variable) break;
        if (!set_path(variable, argv[2])) return fail("bad path");
    }
    if (argc < 2 || argv[1][0] == L'-') {
        fputs("usage: restomod-launch [--files <manifest>] [--log <file>] [--settings <file>] <game.exe> [mod folder]...\n", stderr);
        return 2;
    }

    wchar_t *name;
    if (!GetFullPathNameW(argv[1], PATH_CHARS, game, &name) || !name) return fail("bad game path");
    wcsncpy(folder, game, name - game);

    if (!GetModuleFileNameW(NULL, dll, PATH_CHARS)) return fail("cannot find the runtime");
    wcscpy(wcsrchr(dll, L'\\') + 1, L"restomod-runtime.dll");

    for (int i = 2; i < argc; i++) {
        if (!GetFullPathNameW(argv[i], PATH_CHARS, full, NULL)) return fail("bad mod path");
        if (wcslen(mods) + wcslen(full) + 2 > PATH_CHARS) return fail("too many mods");
        if (*mods) wcscat(mods, L";");
        wcscat(mods, full);
    }
    SetEnvironmentVariableW(L"RESTOMOD_MODS", *mods ? mods : NULL);

    STARTUPINFOW startup = {.cb = sizeof startup};
    PROCESS_INFORMATION child;
    if (!CreateProcessW(game, NULL, NULL, NULL, FALSE, CREATE_SUSPENDED, NULL, folder, &startup, &child))
        return fail("cannot start the game");

    if (!inject(child.hProcess, dll)) {
        int code = fail("cannot load restomod-runtime.dll into the game");
        TerminateProcess(child.hProcess, 1);
        return code;
    }

    ResumeThread(child.hThread);
    printf("started, pid %lu\n", child.dwProcessId);
    fflush(stdout);
    WaitForSingleObject(child.hProcess, INFINITE);

    DWORD code = 0;
    GetExitCodeProcess(child.hProcess, &code);
    printf("game ended with code %lu\n", code);
    return 0;
}
