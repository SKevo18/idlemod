// Test only: checks scripts without starting the game. It maps the exe of the game into its own memory, runs the scripts
// against it and uses every entry of the menu. So it finds wrong addresses and patches, errors in handlers, and code that
// expects a level while there is none. It cannot tell whether a cheat does what it says.
//
//     check.exe path\to\game.exe path\to\mod...
#include <stdint.h>
#include <stdio.h>
#include <windows.h>

#include "MinHook.h"
#include "overlay.h"
#include "runtime.h"

extern FILE *log_file;
extern wchar_t runtime_dir[MAX_PATH];
BOOL sha256_file(const wchar_t *path, char hex[65]);
LONG CALLBACK log_crash(EXCEPTION_POINTERS *info);
void start_lua(const wchar_t *mods, const char *hash, const void *base);

#define GAME_BASE ((void *)0x400000)

// The size of the exe in memory, or 0.
static DWORD image_size(const wchar_t *path) {
    BYTE head[4096];
    DWORD read = 0;
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    ReadFile(file, head, sizeof head, &read, NULL);
    CloseHandle(file);
    LONG start = read == sizeof head ? ((IMAGE_DOS_HEADER *)head)->e_lfanew : 0;
    if (start <= 0 || start > (LONG)(sizeof head - sizeof(IMAGE_NT_HEADERS))) return 0;
    return ((IMAGE_NT_HEADERS *)(head + start))->OptionalHeader.SizeOfImage;
}

// Windows can put a heap or a stack where the exe of the game has to be. So this program starts itself again, until the
// place is free, and reserves it before anything else can take it.
static int run_again(DWORD size) {
    SetEnvironmentVariableW(L"RESTOMOD_CHECK", L"1");
    for (int i = 0; size && i < 50; i++) {
        STARTUPINFOW startup = {.cb = sizeof startup};
        PROCESS_INFORMATION child;
        DWORD code = 2;
        if (!CreateProcessW(NULL, GetCommandLineW(), NULL, NULL, TRUE, CREATE_SUSPENDED, NULL, NULL, &startup, &child)) break;
        if (VirtualAllocEx(child.hProcess, GAME_BASE, size, MEM_RESERVE, PAGE_NOACCESS)) {
            ResumeThread(child.hThread);
            WaitForSingleObject(child.hProcess, INFINITE);
            GetExitCodeProcess(child.hProcess, &code);
            return code;
        }
        TerminateProcess(child.hProcess, 2);
    }
    log_line("error: no place for the exe");
    return 2;
}

// Ends without the dialog of the system. log_crash has written down the place.
static LONG WINAPI end_quietly(EXCEPTION_POINTERS *info) {
    log_line("error: crashed with %08lX, the entry in the line above did it", info->ExceptionRecord->ExceptionCode);
    TerminateProcess(GetCurrentProcess(), 1);
    return EXCEPTION_EXECUTE_HANDLER;
}

// Loads the DLLs that lie next to the exe, because scripts can call their functions. The ones of Windows are not needed.
static void load_libraries(const BYTE *base, const wchar_t *path) {
    const IMAGE_NT_HEADERS *head = (const void *)(base + ((const IMAGE_DOS_HEADER *)base)->e_lfanew);
    DWORD start = head->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!start) return;
    for (const IMAGE_IMPORT_DESCRIPTOR *entry = (const void *)(base + start); entry->Name; entry++) {
        wchar_t file[MAX_PATH + 260];
        wcscpy(file, path);
        swprintf(wcsrchr(file, L'\\') + 1, 260, L"%hs", (const char *)base + entry->Name);
        if (GetFileAttributesW(file) == INVALID_FILE_ATTRIBUTES) continue;
        if (!LoadLibraryExW(file, NULL, LOAD_WITH_ALTERED_SEARCH_PATH))
            log_line("cannot load %ls (error %lu)", file, GetLastError());
    }
}

int wmain(int argc, wchar_t **argv) {
    static wchar_t mods[32768], full[MAX_PATH];
    char hash[65];
    log_file = stdout;
    if (argc < 3) return 2;
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
    SetUnhandledExceptionFilter(end_quietly);
    if (!GetEnvironmentVariableW(L"RESTOMOD_CHECK", NULL, 0)) return run_again(image_size(argv[1]));
    VirtualFree(GAME_BASE, 0, MEM_RELEASE);
    if (!sha256_file(argv[1], hash)) return 2;

    // Its own base address is elsewhere, see build.sh, so the exe gets the address that it wants.
    HMODULE exe = LoadLibraryExW(argv[1], NULL, DONT_RESOLVE_DLL_REFERENCES);
    if (!exe) {
        log_line("error: cannot map the exe (error %lu)", GetLastError());
        return 2;
    }
    GetFullPathNameW(argv[1], MAX_PATH, full, NULL);
    load_libraries((const BYTE *)exe, full);
    main_thread = GetCurrentThreadId();
    GetModuleFileNameW(NULL, runtime_dir, MAX_PATH);
    wcsrchr(runtime_dir, L'\\')[1] = 0;
    for (int i = 2; i < argc; i++) {
        GetFullPathNameW(argv[i], MAX_PATH, full, NULL);
        if (*mods) wcscat(mods, L";");
        wcscat(mods, full);
    }
    AddVectoredExceptionHandler(1, log_crash);
    MH_Initialize();
    start_lua(mods, hash, exe);

    // frames without a level, then every entry on and off, by keyboard and as a command
    for (int i = 0; i < 3; i++) overlay_frame(800, 600);
    overlay_event("key", VK_OEM_3, NULL);
    overlay_frame(800, 600);
    overlay_event("check", 0, NULL);
    for (int i = 0; i < 3; i++) overlay_frame(640, 480);
    log_line("checked");
    fflush(stdout);
    TerminateProcess(GetCurrentProcess(), 0);
    return 0;
}
