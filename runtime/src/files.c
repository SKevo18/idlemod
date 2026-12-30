#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#include <windows.h>

#include "MinHook.h"
#include "runtime.h"

typedef struct {
    int64_t start, size, offset; // start in the modified archive, offset in the source
    BOOL from_data;
} Piece;

typedef struct {
    wchar_t path[MAX_PATH];
    char name[MAX_PATH * 3]; // the path for the log
    HANDLE original;
    int64_t size;
    Piece *pieces;
    int count;
} ServedFile;

typedef struct {
    HANDLE handle;
    ServedFile *file;
    int64_t position;
} OpenFileEntry;

#define MAX_OPEN 256
#define FILL_SIZE (16 << 20) // of a mapping at once, a multiple of the 64 KB that views start at

static ServedFile *files; // does not move after the start
static int file_count;
static HANDLE data_file;

static CRITICAL_SECTION lock;
static OpenFileEntry open_files[MAX_OPEN];
static volatile LONG open_count;

static HANDLE(WINAPI *real_CreateFileA)(LPCSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
static HANDLE(WINAPI *real_CreateFileW)(LPCWSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
static BOOL(WINAPI *real_ReadFile)(HANDLE, LPVOID, DWORD, LPDWORD, LPOVERLAPPED);
static DWORD(WINAPI *real_SetFilePointer)(HANDLE, LONG, PLONG, DWORD);
static BOOL(WINAPI *real_SetFilePointerEx)(HANDLE, LARGE_INTEGER, PLARGE_INTEGER, DWORD);
static DWORD(WINAPI *real_GetFileSize)(HANDLE, LPDWORD);
static BOOL(WINAPI *real_GetFileSizeEx)(HANDLE, PLARGE_INTEGER);
static BOOL(WINAPI *real_GetFileInformationByHandle)(HANDLE, LPBY_HANDLE_FILE_INFORMATION);
static HANDLE(WINAPI *real_CreateFileMappingA)(HANDLE, LPSECURITY_ATTRIBUTES, DWORD, DWORD, DWORD, LPCSTR);
static HANDLE(WINAPI *real_CreateFileMappingW)(HANDLE, LPSECURITY_ATTRIBUTES, DWORD, DWORD, DWORD, LPCWSTR);
static BOOL(WINAPI *real_CloseHandle)(HANDLE);
static HANDLE(WINAPI *real_FindFirstFileA)(LPCSTR, LPWIN32_FIND_DATAA);
static HANDLE(WINAPI *real_FindFirstFileW)(LPCWSTR, LPWIN32_FIND_DATAW);
static HANDLE(WINAPI *real_FindFirstFileExA)(LPCSTR, FINDEX_INFO_LEVELS, LPVOID, FINDEX_SEARCH_OPS, LPVOID, DWORD);
static HANDLE(WINAPI *real_FindFirstFileExW)(LPCWSTR, FINDEX_INFO_LEVELS, LPVOID, FINDEX_SEARCH_OPS, LPVOID, DWORD);
static BOOL(WINAPI *real_GetFileAttributesExA)(LPCSTR, GET_FILEEX_INFO_LEVELS, LPVOID);
static BOOL(WINAPI *real_GetFileAttributesExW)(LPCWSTR, GET_FILEEX_INFO_LEVELS, LPVOID);

// Returns the entry of a handle and keeps the lock, or returns NULL without the lock.
static OpenFileEntry *find_open(HANDLE handle) {
    if (!open_count || handle == INVALID_HANDLE_VALUE || !handle) return NULL;
    EnterCriticalSection(&lock);
    for (int i = 0; i < MAX_OPEN; i++)
        if (open_files[i].file && open_files[i].handle == handle) return &open_files[i];
    LeaveCriticalSection(&lock);
    return NULL;
}

static ServedFile *find_served(const wchar_t *path) {
    wchar_t full[MAX_PATH];
    if (!path) return NULL;
    DWORD length = GetFullPathNameW(path, MAX_PATH, full, NULL);
    if (!length || length >= MAX_PATH) return NULL;
    for (int i = 0; i < file_count; i++)
        if (!_wcsicmp(files[i].path, full)) return &files[i];
    return NULL;
}

static ServedFile *find_served_a(const char *path) {
    wchar_t wide[MAX_PATH];
    return path && MultiByteToWideChar(CP_ACP, 0, path, -1, wide, MAX_PATH) ? find_served(wide) : NULL;
}

static BOOL only_reads(DWORD access, DWORD disposition) {
    return !(access & GENERIC_WRITE) && (disposition == OPEN_EXISTING || disposition == OPEN_ALWAYS);
}

static void forget(OpenFileEntry *entry) {
    entry->file = NULL;
    open_count--;
    LeaveCriticalSection(&lock);
}

// Remembers a new handle. The file is NULL for a handle of any other file.
static HANDLE opened(ServedFile *file, HANDLE handle) {
    if (handle == INVALID_HANDLE_VALUE) return handle;
    DWORD error = GetLastError();
    OpenFileEntry *old = find_open(handle);
    if (old && old->file == file) {
        // CreateFileA can call CreateFileW, and then both hooks see the new handle.
        old->position = 0;
        LeaveCriticalSection(&lock);
        file = NULL;
    } else if (old) {
        // The game closed the old handle in a way that no hook sees.
        forget(old);
    }
    if (file) {
        EnterCriticalSection(&lock);
        OpenFileEntry *entry = NULL;
        for (int i = 0; i < MAX_OPEN && !entry; i++)
            if (!open_files[i].file) entry = &open_files[i];
        if (entry) {
            *entry = (OpenFileEntry){handle, file, 0};
            open_count++;
        }
        LeaveCriticalSection(&lock);
        log_line(entry ? "the game opened %s" : "error: too many open files, %s is not modified", file->name);
    }
    SetLastError(error);
    return handle;
}

static HANDLE WINAPI hook_CreateFileW(LPCWSTR path, DWORD access, DWORD share, LPSECURITY_ATTRIBUTES security,
                                      DWORD disposition, DWORD flags, HANDLE template) {
    ServedFile *file = only_reads(access, disposition) ? find_served(path) : NULL;
    return opened(file, real_CreateFileW(path, access, share, security, disposition, flags, template));
}

static HANDLE WINAPI hook_CreateFileA(LPCSTR path, DWORD access, DWORD share, LPSECURITY_ATTRIBUTES security,
                                      DWORD disposition, DWORD flags, HANDLE template) {
    ServedFile *file = only_reads(access, disposition) ? find_served_a(path) : NULL;
    return opened(file, real_CreateFileA(path, access, share, security, disposition, flags, template));
}

static BOOL WINAPI hook_CloseHandle(HANDLE handle) {
    OpenFileEntry *entry = find_open(handle);
    if (entry) forget(entry);
    return real_CloseHandle(handle);
}

static BOOL read_at(HANDLE handle, int64_t offset, uint8_t *buffer, DWORD size) {
    while (size) {
        OVERLAPPED at = {.Offset = (DWORD)offset, .OffsetHigh = (DWORD)(offset >> 32)};
        DWORD done = 0;
        if (!real_ReadFile(handle, buffer, size, &done, &at) || !done) return FALSE;
        buffer += done;
        offset += done;
        size -= done;
    }
    return TRUE;
}

// Returns the number of bytes, which is only less than wanted at the end of the file, or -1.
static int64_t read_pieces(const ServedFile *file, int64_t position, uint8_t *buffer, DWORD wanted) {
    if (position >= file->size) return 0;
    if (wanted > file->size - position) wanted = (DWORD)(file->size - position);

    int low = 0, high = file->count - 1;
    while (low < high) {
        int middle = (low + high + 1) / 2;
        if (file->pieces[middle].start <= position) low = middle;
        else high = middle - 1;
    }
    for (DWORD done = 0; done < wanted; low++) {
        const Piece *piece = &file->pieces[low];
        int64_t inside = position + done - piece->start;
        DWORD size = wanted - done;
        if (size > piece->size - inside) size = (DWORD)(piece->size - inside);
        if (!read_at(piece->from_data ? data_file : file->original, piece->offset + inside, buffer + done, size))
            return -1;
        done += size;
    }
    return wanted;
}

static BOOL WINAPI hook_ReadFile(HANDLE handle, LPVOID buffer, DWORD wanted, LPDWORD read, LPOVERLAPPED overlapped) {
    OpenFileEntry *entry = find_open(handle);
    if (!entry) return real_ReadFile(handle, buffer, wanted, read, overlapped);

    int64_t position = entry->position;
    if (overlapped) position = (int64_t)overlapped->OffsetHigh << 32 | overlapped->Offset;
    int64_t done = read_pieces(entry->file, position, buffer, wanted);
    if (done >= 0) entry->position = position + done;
    LeaveCriticalSection(&lock);

    if (read) *read = done > 0 ? (DWORD)done : 0;
    if (done < 0) {
        log_line("cannot read a modified file at %lld (error %lu)", position, GetLastError());
        return FALSE;
    }
    if (overlapped) {
        overlapped->Internal = 0;
        overlapped->InternalHigh = (ULONG_PTR)done;
        if (overlapped->hEvent) SetEvent(overlapped->hEvent);
        if (!done && wanted) {
            SetLastError(ERROR_HANDLE_EOF);
            return FALSE;
        }
    }
    return TRUE;
}

// Moves the position of a served file. Returns FALSE with the last error set for a position before the start.
static BOOL seek(OpenFileEntry *entry, int64_t distance, DWORD method, int64_t *position) {
    int64_t from = method == FILE_CURRENT ? entry->position : method == FILE_END ? entry->file->size : 0;
    BOOL valid = from + distance >= 0;
    if (valid) *position = entry->position = from + distance;
    LeaveCriticalSection(&lock);
    SetLastError(valid ? NO_ERROR : ERROR_NEGATIVE_SEEK);
    return valid;
}

static DWORD WINAPI hook_SetFilePointer(HANDLE handle, LONG low, PLONG high, DWORD method) {
    OpenFileEntry *entry = find_open(handle);
    if (!entry) return real_SetFilePointer(handle, low, high, method);
    int64_t distance = high ? (int64_t)*high << 32 | (DWORD)low : low, position;
    if (!seek(entry, distance, method, &position)) return INVALID_SET_FILE_POINTER;
    if (high) *high = (LONG)(position >> 32);
    return (DWORD)position;
}

static BOOL WINAPI hook_SetFilePointerEx(HANDLE handle, LARGE_INTEGER distance, PLARGE_INTEGER result, DWORD method) {
    OpenFileEntry *entry = find_open(handle);
    if (!entry) return real_SetFilePointerEx(handle, distance, result, method);
    int64_t position;
    if (!seek(entry, distance.QuadPart, method, &position)) return FALSE;
    if (result) result->QuadPart = position;
    return TRUE;
}

static BOOL served_size(HANDLE handle, int64_t *size) {
    OpenFileEntry *entry = find_open(handle);
    if (!entry) return FALSE;
    *size = entry->file->size;
    LeaveCriticalSection(&lock);
    return TRUE;
}

static DWORD WINAPI hook_GetFileSize(HANDLE handle, LPDWORD high) {
    int64_t size;
    if (!served_size(handle, &size)) return real_GetFileSize(handle, high);
    if (high) *high = (DWORD)(size >> 32);
    SetLastError(NO_ERROR);
    return (DWORD)size;
}

static BOOL WINAPI hook_GetFileSizeEx(HANDLE handle, PLARGE_INTEGER result) {
    int64_t size;
    if (!served_size(handle, &size)) return real_GetFileSizeEx(handle, result);
    result->QuadPart = size;
    return TRUE;
}

static BOOL WINAPI hook_GetFileInformationByHandle(HANDLE handle, LPBY_HANDLE_FILE_INFORMATION info) {
    int64_t size;
    if (!real_GetFileInformationByHandle(handle, info)) return FALSE;
    if (served_size(handle, &size)) {
        info->nFileSizeLow = (DWORD)size;
        info->nFileSizeHigh = (DWORD)(size >> 32);
    }
    return TRUE;
}

// Some C libraries take the size of a file from its folder. A game must not see the size of the original there.
static void set_size(const ServedFile *file, DWORD *low, DWORD *high) {
    if (!file) return;
    *low = (DWORD)file->size;
    *high = (DWORD)(file->size >> 32);
}

static HANDLE WINAPI hook_FindFirstFileA(LPCSTR path, LPWIN32_FIND_DATAA data) {
    HANDLE handle = real_FindFirstFileA(path, data);
    DWORD error = GetLastError();
    if (handle != INVALID_HANDLE_VALUE) set_size(find_served_a(path), &data->nFileSizeLow, &data->nFileSizeHigh);
    SetLastError(error);
    return handle;
}

static HANDLE WINAPI hook_FindFirstFileW(LPCWSTR path, LPWIN32_FIND_DATAW data) {
    HANDLE handle = real_FindFirstFileW(path, data);
    DWORD error = GetLastError();
    if (handle != INVALID_HANDLE_VALUE) set_size(find_served(path), &data->nFileSizeLow, &data->nFileSizeHigh);
    SetLastError(error);
    return handle;
}

static HANDLE WINAPI hook_FindFirstFileExA(LPCSTR path, FINDEX_INFO_LEVELS level, LPVOID data,
                                           FINDEX_SEARCH_OPS search, LPVOID filter, DWORD flags) {
    HANDLE handle = real_FindFirstFileExA(path, level, data, search, filter, flags);
    WIN32_FIND_DATAA *found = data;
    DWORD error = GetLastError();
    if (handle != INVALID_HANDLE_VALUE) set_size(find_served_a(path), &found->nFileSizeLow, &found->nFileSizeHigh);
    SetLastError(error);
    return handle;
}

static HANDLE WINAPI hook_FindFirstFileExW(LPCWSTR path, FINDEX_INFO_LEVELS level, LPVOID data,
                                           FINDEX_SEARCH_OPS search, LPVOID filter, DWORD flags) {
    HANDLE handle = real_FindFirstFileExW(path, level, data, search, filter, flags);
    WIN32_FIND_DATAW *found = data;
    DWORD error = GetLastError();
    if (handle != INVALID_HANDLE_VALUE) set_size(find_served(path), &found->nFileSizeLow, &found->nFileSizeHigh);
    SetLastError(error);
    return handle;
}

static BOOL WINAPI hook_GetFileAttributesExA(LPCSTR path, GET_FILEEX_INFO_LEVELS level, LPVOID data) {
    WIN32_FILE_ATTRIBUTE_DATA *found = data;
    if (!real_GetFileAttributesExA(path, level, data)) return FALSE;
    set_size(find_served_a(path), &found->nFileSizeLow, &found->nFileSizeHigh);
    return TRUE;
}

static BOOL WINAPI hook_GetFileAttributesExW(LPCWSTR path, GET_FILEEX_INFO_LEVELS level, LPVOID data) {
    WIN32_FILE_ATTRIBUTE_DATA *found = data;
    if (!real_GetFileAttributesExW(path, level, data)) return FALSE;
    set_size(find_served(path), &found->nFileSizeLow, &found->nFileSizeHigh);
    return TRUE;
}

static BOOL fill_mapping(HANDLE mapping, const ServedFile *file, int64_t size) {
    for (int64_t done = 0; done < size; done += FILL_SIZE) {
        DWORD part = size - done < FILL_SIZE ? (DWORD)(size - done) : FILL_SIZE;
        void *view = MapViewOfFile(mapping, FILE_MAP_WRITE, (DWORD)(done >> 32), (DWORD)done, part);
        if (!view) return FALSE;
        BOOL ok = read_pieces(file, done, view, part) == part;
        UnmapViewOfFile(view);
        if (!ok) return FALSE;
    }
    return TRUE;
}

// Returns a mapping with the content of a served file, which has no file behind it. So the game can map any part of
// it without another hook. Returns NULL when the game has to use the original.
static HANDLE map_served(HANDLE handle, DWORD protect, DWORD high, DWORD low) {
    OpenFileEntry *entry = find_open(handle);
    if (!entry) return NULL;
    const ServedFile *file = entry->file;
    LeaveCriticalSection(&lock);

    if (protect & (PAGE_READWRITE | PAGE_EXECUTE_READWRITE)) {
        log_line("error: the game wants to write to %s, which is not modified", file->name);
        return NULL;
    }
    int64_t size = (int64_t)high << 32 | low;
    if (!size || size > file->size) size = file->size;
    HANDLE mapping = real_CreateFileMappingW(INVALID_HANDLE_VALUE, NULL, PAGE_READWRITE, (DWORD)(size >> 32),
                                             (DWORD)size, NULL);
    if (mapping && fill_mapping(mapping, file, size)) {
        log_line("the game mapped %s", file->name);
        SetLastError(NO_ERROR);
        return mapping;
    }
    log_line("error: cannot map %s (error %lu), it is not modified", file->name, GetLastError());
    if (mapping) real_CloseHandle(mapping);
    return NULL;
}

static HANDLE WINAPI hook_CreateFileMappingA(HANDLE handle, LPSECURITY_ATTRIBUTES security, DWORD protect, DWORD high,
                                             DWORD low, LPCSTR name) {
    HANDLE mapping = map_served(handle, protect, high, low);
    return mapping ? mapping : real_CreateFileMappingA(handle, security, protect, high, low, name);
}

static HANDLE WINAPI hook_CreateFileMappingW(HANDLE handle, LPSECURITY_ATTRIBUTES security, DWORD protect, DWORD high,
                                             DWORD low, LPCWSTR name) {
    HANDLE mapping = map_served(handle, protect, high, low);
    return mapping ? mapping : real_CreateFileMappingW(handle, security, protect, high, low, name);
}

static HANDLE open_source(const wchar_t *path) {
    return CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
                       FILE_FLAG_RANDOM_ACCESS, NULL);
}

static BOOL add_file(const wchar_t *folder, const wchar_t *name) {
    if (wcslen(folder) + wcslen(name) >= MAX_PATH) return FALSE;
    if (file_count % 64 == 0) {
        ServedFile *grown = realloc(files, (file_count + 64) * sizeof *grown);
        if (!grown) return FALSE;
        files = grown;
    }
    ServedFile *file = &files[file_count++];
    *file = (ServedFile){0};
    wcscpy_s(file->path, MAX_PATH, folder);
    wcscat_s(file->path, MAX_PATH, name);
    to_utf8(file->path, file->name, sizeof file->name);
    file->original = open_source(file->path);
    if (file->original == INVALID_HANDLE_VALUE) log_line("error: cannot open %s (error %lu)", file->name, GetLastError());
    return file->original != INVALID_HANDLE_VALUE;
}

static BOOL add_piece(BOOL from_data, int64_t offset, int64_t size) {
    if (!file_count || offset < 0 || size <= 0) return FALSE;
    ServedFile *file = &files[file_count - 1];
    if (file->count % 256 == 0) {
        Piece *grown = realloc(file->pieces, (file->count + 256) * sizeof *grown);
        if (!grown) return FALSE;
        file->pieces = grown;
    }
    file->pieces[file->count++] = (Piece){file->size, size, offset, from_data};
    file->size += size;
    return TRUE;
}

// The manifest has a line "file <path in the game folder>" for each modified file, and below it a line
// "base <offset> <size>" or "data <offset> <size>" for each piece.
static BOOL read_manifest(FILE *manifest, const wchar_t *game_folder) {
    char line[1024];
    while (fgets(line, sizeof line, manifest)) {
        int64_t offset, size;
        wchar_t name[MAX_PATH];
        line[strcspn(line, "\r\n")] = 0;
        BOOL ok = FALSE;
        if (!strncmp(line, "file ", 5))
            ok = MultiByteToWideChar(CP_UTF8, 0, line + 5, -1, name, MAX_PATH) && add_file(game_folder, name);
        else if (sscanf(line, "base %lld %lld", &offset, &size) == 2) ok = add_piece(FALSE, offset, size);
        else if (sscanf(line, "data %lld %lld", &offset, &size) == 2) ok = add_piece(TRUE, offset, size);
        if (!ok) {
            log_line("error: bad line in the manifest: %s", line);
            return FALSE;
        }
    }
    return file_count > 0;
}

BOOL files_start(const wchar_t *manifest_path, const wchar_t *game_folder) {
    wchar_t data_path[MAX_PATH];
    const wchar_t *slash = wcsrchr(manifest_path, L'\\');
    FILE *manifest = _wfopen(manifest_path, L"rb");
    if (!manifest || !slash || slash - manifest_path > MAX_PATH - 16) {
        log_line("error: cannot open the manifest");
        if (manifest) fclose(manifest);
        return FALSE;
    }
    _snwprintf_s(data_path, MAX_PATH, _TRUNCATE, L"%.*lsdata.bin", (int)(slash + 1 - manifest_path), manifest_path);
    data_file = open_source(data_path);
    BOOL ok = data_file != INVALID_HANDLE_VALUE && read_manifest(manifest, game_folder);
    fclose(manifest);
    if (!ok) return FALSE;

    InitializeCriticalSection(&lock);
#define HOOK(name) {#name, hook_##name, (void **)&real_##name}
    static const struct {
        const char *name;
        void *hook;
        void **real;
    } hooks[] = {
        HOOK(CreateFileA), HOOK(CreateFileW), HOOK(ReadFile), HOOK(SetFilePointer), HOOK(SetFilePointerEx),
        HOOK(GetFileSize), HOOK(GetFileSizeEx), HOOK(GetFileInformationByHandle), HOOK(CreateFileMappingA),
        HOOK(CreateFileMappingW), HOOK(CloseHandle), HOOK(FindFirstFileA), HOOK(FindFirstFileW),
        HOOK(FindFirstFileExA), HOOK(FindFirstFileExW), HOOK(GetFileAttributesExA), HOOK(GetFileAttributesExW),
    };
    // The functions of kernel32 only jump to kernelbase, and the C library of Windows calls kernelbase directly.
    HMODULE kernel32 = GetModuleHandleW(L"kernel32.dll"), kernelbase = GetModuleHandleW(L"kernelbase.dll");
    for (size_t i = 0; i < sizeof hooks / sizeof *hooks; i++) {
        FARPROC target = kernelbase ? GetProcAddress(kernelbase, hooks[i].name) : NULL;
        if (!target) target = GetProcAddress(kernel32, hooks[i].name);
        MH_STATUS status = MH_CreateHook((void *)target, hooks[i].hook, hooks[i].real);
        if (status != MH_OK) {
            log_line("error: cannot hook %s: %s", hooks[i].name, MH_StatusToString(status));
            return FALSE;
        }
    }
    if (MH_EnableHook(MH_ALL_HOOKS) != MH_OK) return FALSE;
    for (int i = 0; i < file_count; i++)
        log_line("serving %s, %lld bytes in %d pieces", files[i].name, files[i].size, files[i].count);
    return TRUE;
}
