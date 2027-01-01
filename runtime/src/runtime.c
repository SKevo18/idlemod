#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <windows.h>
#include <wincrypt.h>

#include "MinHook.h"
#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"
#include "net.h"
#include "overlay.h"
#include "runtime.h"

FILE *log_file;
DWORD main_thread;
static const void *game_base;
wchar_t runtime_dir[MAX_PATH]; // with a backslash at the end

void to_utf8(const wchar_t *text, char *out, int size) {
    if (!WideCharToMultiByte(CP_UTF8, 0, text, -1, out, size, NULL, NULL)) *out = 0;
}

// Lua uses this function instead of fopen, whose names cannot have every character. See build.sh.
FILE *restomod_fopen(const char *name, const char *mode) {
    wchar_t wide_name[MAX_PATH], wide_mode[16];
    if (!MultiByteToWideChar(CP_UTF8, 0, name, -1, wide_name, MAX_PATH) ||
        !MultiByteToWideChar(CP_UTF8, 0, mode, -1, wide_mode, 16)) {
        errno = EINVAL;
        return NULL;
    }
    return _wfopen(wide_name, wide_mode);
}

void log_line(const char *format, ...) {
    if (!log_file) return;
    SYSTEMTIME t;
    GetLocalTime(&t);
    fprintf(log_file, "%02d:%02d:%02d.%03d ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    va_list args;
    va_start(args, format);
    vfprintf(log_file, format, args);
    va_end(args);
    fputc('\n', log_file);
    fflush(log_file);
}

// Logs the place of an access violation and the likely callers, then lets the game handle it as before.
LONG CALLBACK log_crash(EXCEPTION_POINTERS *info) {
    static LONG count;
    if (info->ExceptionRecord->ExceptionCode != EXCEPTION_ACCESS_VIOLATION || InterlockedIncrement(&count) > 3)
        return EXCEPTION_CONTINUE_SEARCH;

    char callers[256] = "";
    int length = 0;
    uint8_t *base = (uint8_t *)(game_base ? game_base : GetModuleHandleW(NULL));
    uint8_t *code = base + 0x1000, *code_end = code;
    MEMORY_BASIC_INFORMATION region;
    if (VirtualQuery(code, &region, sizeof region)) code_end = (uint8_t *)region.BaseAddress + region.RegionSize;

    uint8_t **stack = (uint8_t **)info->ContextRecord->Esp;
    uint8_t **stack_end = (uint8_t **)((NT_TIB *)NtCurrentTeb())->StackBase;
    for (int found = 0; stack < stack_end && found < 12; stack++) {
        if (*stack < code + 5 || *stack >= code_end || (*stack)[-5] != 0xE8) continue;
        length += snprintf(callers + length, sizeof callers - length, " %p", *stack);
        found++;
    }
    uint8_t *place = info->ExceptionRecord->ExceptionAddress;
    HMODULE module = NULL;
    char name[MAX_PATH] = "";
    if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           (LPCSTR)place, &module))
        GetModuleFileNameA(module, name, sizeof name);
    const char *file = strrchr(name, '\\');
    log_line("access violation at %p, %s + 0x%X, address %p, %s thread, called from%s", place,
             file ? file + 1 : "no module", (unsigned)(place - (uint8_t *)module),
             (void *)info->ExceptionRecord->ExceptionInformation[1],
             GetCurrentThreadId() == main_thread ? "main" : "another", callers);
    return EXCEPTION_CONTINUE_SEARCH;
}

static BOOL write_code(void *address, const void *bytes, SIZE_T size) {
    DWORD old;
    if (!VirtualProtect(address, size, PAGE_EXECUTE_READWRITE, &old)) return FALSE;
    memcpy(address, bytes, size);
    VirtualProtect(address, size, old, &old);
    return FlushInstructionCache(GetCurrentProcess(), address, size);
}

static uint8_t *put_jump(uint8_t *at, const void *target) {
    int32_t distance = (int32_t)((intptr_t)target - (intptr_t)(at + 5));
    *at = 0xE9;
    memcpy(at + 1, &distance, 4);
    return at + 5;
}

// SHA-256 of a file as lower-case hex.
BOOL sha256_file(const wchar_t *path, char hex[65]) {
    BOOL ok = FALSE;
    HCRYPTPROV provider = 0;
    HCRYPTHASH hash = 0;
    static BYTE buffer[1 << 16];
    BYTE digest[32];
    DWORD size = sizeof digest;
    FILE *file = _wfopen(path, L"rb");
    if (!file) return FALSE;

    if (CryptAcquireContextA(&provider, NULL, NULL, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) &&
        CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hash)) {
        size_t n;
        ok = TRUE;
        while (ok && (n = fread(buffer, 1, sizeof buffer, file)) > 0) ok = CryptHashData(hash, buffer, n, 0);
        ok = ok && !ferror(file) && CryptGetHashParam(hash, HP_HASHVAL, digest, &size, 0);
        for (DWORD i = 0; ok && i < size; i++) snprintf(hex + 2 * i, 3, "%02x", digest[i]);
    }
    if (hash) CryptDestroyHash(hash);
    if (provider) CryptReleaseContext(provider, 0);
    fclose(file);
    return ok;
}

// core.log(text)
static int l_log(lua_State *L) {
    log_line("%s", luaL_checkstring(L, 1));
    return 0;
}

// core.hook(target, callback) -> address of the original function, or nil and a message
//
// The Lua state belongs to the main thread. A gate in front of the callback sends calls from any other thread
// straight to the original function.
static int l_hook(lua_State *L) {
    static uint8_t *gates, *gates_end;
    const int gate_size = 32;
    void *target = (void *)(uintptr_t)luaL_checknumber(L, 1);
    void *callback = (void *)(uintptr_t)luaL_checknumber(L, 2);
    void *original;

    if (gates == gates_end) {
        gates = VirtualAlloc(NULL, 0x10000, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
        if (!gates) return luaL_error(L, "out of memory for hooks");
        gates_end = gates + 0x10000;
    }
    MH_STATUS status = MH_CreateHook(target, gates, &original);
    if (status == MH_OK) {
        uint8_t *p = gates;
        memcpy(p, "\x64\xA1\x24\x00\x00\x00", 6);  // mov eax, fs:[24h], the thread id
        p[6] = 0x3D;                                // cmp eax, main_thread
        memcpy(p + 7, &main_thread, 4);
        memcpy(p + 11, "\x75\x05", 2);              // jne to the second jump
        put_jump(put_jump(p + 13, callback), original);
        FlushInstructionCache(GetCurrentProcess(), p, gate_size);
        status = MH_EnableHook(target);
        if (status != MH_OK) MH_RemoveHook(target);
    }
    if (status != MH_OK) {
        lua_pushnil(L);
        lua_pushstring(L, MH_StatusToString(status));
        return 2;
    }
    gates += gate_size;
    lua_pushnumber(L, (uintptr_t)original);
    return 1;
}

// core.unhook(target)
static int l_unhook(lua_State *L) {
    void *target = (void *)(uintptr_t)luaL_checknumber(L, 1);
    lua_pushboolean(L, MH_RemoveHook(target) == MH_OK);
    return 1;
}

// core.write(address, bytes)
static int l_write(lua_State *L) {
    size_t size;
    void *address = (void *)(uintptr_t)luaL_checknumber(L, 1);
    const char *bytes = luaL_checklstring(L, 2, &size);
    lua_pushboolean(L, write_code(address, bytes, size));
    return 1;
}

// core.readable(address, size) -> whether the memory can be read. Reading anything else would end the game.
static int l_readable(lua_State *L) {
    uintptr_t at = (uintptr_t)luaL_checknumber(L, 1), end = at + (uintptr_t)luaL_checknumber(L, 2);
    MEMORY_BASIC_INFORMATION region;
    while (at < end && VirtualQuery((void *)at, &region, sizeof region) && region.State == MEM_COMMIT &&
           !(region.Protect & (PAGE_NOACCESS | PAGE_GUARD)))
        at = (uintptr_t)region.BaseAddress + region.RegionSize;
    lua_pushboolean(L, at >= end);
    return 1;
}

// core.time() -> seconds since some moment, with a resolution far below a millisecond
static int l_time(lua_State *L) {
    LARGE_INTEGER ticks, per_second;
    QueryPerformanceCounter(&ticks);
    QueryPerformanceFrequency(&per_second);
    lua_pushnumber(L, (double)ticks.QuadPart / per_second.QuadPart);
    return 1;
}

static int traceback(lua_State *L) {
    luaL_traceback(L, L, lua_tostring(L, 1), 1);
    return 1;
}

// Runs lua/restomod/init.lua, which loads the mods. The base is the address of the exe.
void start_lua(const wchar_t *mods, const char *hash, const void *base) {
    game_base = base;
    static const luaL_Reg functions[] = {
        {"log", l_log},             {"hook", l_hook},           {"unhook", l_unhook},   {"write", l_write},
        {"overlay", l_overlay},     {"panel", l_panel},         {"screen", l_screen},   {"screenshot", l_screenshot},
        {"rectangle", l_rectangle}, {"text", l_text},           {"text_width", l_text_width},
        {"capture", l_capture},     {"watch", l_watch},         {"time", l_time},       {"connect", l_connect},
        {"transforms", l_transforms}, {"request", l_request},     {"readable", l_readable}, {NULL, NULL}};
    static char lua_dir[MAX_PATH * 3], lua_mods[32768 * 3], lua_settings[MAX_PATH * 3];
    static wchar_t data_dir[MAX_PATH], settings[MAX_PATH];
    _snwprintf_s(data_dir, MAX_PATH, _TRUNCATE, L"%lsdata", runtime_dir);
    CreateDirectoryW(data_dir, NULL);
    to_utf8(runtime_dir, lua_dir, sizeof lua_dir);
    to_utf8(mods, lua_mods, sizeof lua_mods);
    if (!GetEnvironmentVariableW(L"RESTOMOD_SETTINGS", settings, MAX_PATH)) *settings = 0;
    to_utf8(settings, lua_settings, sizeof lua_settings);

    lua_State *L = luaL_newstate();
    if (!L) {
        log_line("error: cannot start Lua");
        return;
    }
    luaL_openlibs(L);
    net_register(L);
    http_register(L);
    lua_pushcfunction(L, traceback);
    lua_pushfstring(L, "%slua\\", lua_dir);
    int failed = luaL_loadfile(L, lua_pushfstring(L, "%srestomod\\init.lua", lua_tostring(L, 2)));
    if (!failed) {
        lua_newtable(L);
        luaL_register(L, NULL, functions);
        lua_pushnumber(L, (uintptr_t)base);
        lua_setfield(L, -2, "base");
        lua_pushstring(L, hash);
        lua_setfield(L, -2, "sha256");
        lua_pushvalue(L, 2);
        lua_setfield(L, -2, "lua_dir");
        lua_pushfstring(L, "%sdata\\", lua_dir);
        lua_setfield(L, -2, "data_dir");
        lua_pushstring(L, lua_mods);
        lua_setfield(L, -2, "mods");
        lua_pushstring(L, lua_settings);
        lua_setfield(L, -2, "settings");
        failed = lua_pcall(L, 1, 0, 1);
    }
    if (failed) log_line("error: %s", lua_tostring(L, -1));
}

// The rest makes the DLL start by itself. test/check.c has its own start.
#ifndef RESTOMOD_CHECK
static uint8_t *entry_point;
static uint8_t entry_bytes[5];

static void start(void) {
    static wchar_t exe[MAX_PATH], folder[MAX_PATH], log_path[MAX_PATH + 16], manifest[MAX_PATH], mods[32768];
    char hash[65];

    write_code(entry_point, entry_bytes, sizeof entry_bytes);
    main_thread = GetCurrentThreadId();

    GetModuleFileNameW(NULL, exe, MAX_PATH);
    wcscpy_s(folder, MAX_PATH, exe);
    wcsrchr(folder, L'\\')[1] = 0;
    if (!GetEnvironmentVariableW(L"RESTOMOD_LOG", log_path, MAX_PATH))
        _snwprintf_s(log_path, MAX_PATH + 16, _TRUNCATE, L"%lsrestomod.log", folder);
    log_file = _wfopen(log_path, L"w");
    static char exe_name[MAX_PATH * 3];
    to_utf8(exe, exe_name, sizeof exe_name);
    log_line("restomod runtime, %s", exe_name);
    AddVectoredExceptionHandler(1, log_crash);

    if (MH_Initialize() != MH_OK) {
        log_line("error: cannot start MinHook");
        return;
    }
    if (GetEnvironmentVariableW(L"RESTOMOD_FILES", manifest, MAX_PATH) && !files_start(manifest, folder))
        log_line("error: the game runs with its original files");
    if (!GetEnvironmentVariableW(L"RESTOMOD_MODS", mods, sizeof mods / sizeof *mods)) return;
    if (sha256_file(exe, hash)) start_lua(mods, hash, GetModuleHandleW(NULL));
    else log_line("error: cannot read the exe");
}

// The exe's entry point jumps here, on the main thread and outside the loader lock. The game's own entry code
// sees the registers as they were.
__attribute__((naked)) static void entry_stub(void) {
    __asm__("pushfl\n pushal\n call %P0\n popal\n popfl\n jmp *%1" : : "i"(start), "m"(entry_point));
}

BOOL WINAPI DllMain(HINSTANCE self, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason != DLL_PROCESS_ATTACH) return TRUE;
    DisableThreadLibraryCalls(self);
    if (!GetModuleFileNameW(self, runtime_dir, MAX_PATH)) return FALSE;
    wcsrchr(runtime_dir, L'\\')[1] = 0;

    uint8_t *base = (uint8_t *)GetModuleHandleW(NULL);
    IMAGE_NT_HEADERS *headers = (IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    entry_point = base + headers->OptionalHeader.AddressOfEntryPoint;
    memcpy(entry_bytes, entry_point, sizeof entry_bytes);

    uint8_t jump[5];
    int32_t distance = (int32_t)((intptr_t)entry_stub - (intptr_t)(entry_point + 5));
    jump[0] = 0xE9;
    memcpy(jump + 1, &distance, 4);
    return write_code(entry_point, jump, sizeof jump);
}
#endif
