#include "overlay.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "hooks.h"
#include "lauxlib.h"
#include "runtime.h"

static lua_State *lua;
static int handler = LUA_NOREF;

static int screen_width, screen_height, cell_width, cell_height;
static HDC canvas;
static HBITMAP canvas_bitmap;
static HFONT font;
static uint32_t *canvas_pixels;
static Picture panel;
static BOOL panel_visible;
static wchar_t screenshot_path[MAX_PATH];

static int traceback(lua_State *L) {
    luaL_traceback(L, L, lua_tostring(L, 1), 1);
    return 1;
}

void overlay_event(const char *event, int number, const char *text) {
    if (handler == LUA_NOREF) return;
    lua_pushcfunction(lua, traceback);
    lua_rawgeti(lua, LUA_REGISTRYINDEX, handler);
    lua_pushstring(lua, event);
    if (text) lua_pushstring(lua, text);
    else lua_pushinteger(lua, number);
    if (lua_pcall(lua, 2, 0, -4)) {
        log_line("error in the overlay, it is off now: %s", lua_tostring(lua, -1));
        luaL_unref(lua, LUA_REGISTRYINDEX, handler);
        handler = LUA_NOREF;
        panel_visible = FALSE;
        lua_pop(lua, 1);
    }
    lua_pop(lua, 1);
}

static int CALLBACK found_font(const LOGFONTW *logical, const TEXTMETRICW *metric, DWORD type, LPARAM found) {
    (void)logical, (void)metric, (void)type;
    *(BOOL *)found = TRUE;
    return 0;
}

// Prepares a canvas that is as large as the picture, with a font that gives about 30 rows.
static void set_screen(int width, int height) {
    static const wchar_t *const names[] = {L"Consolas", L"Lucida Console", L"Andale Mono", L"Courier New"};
    if (width == screen_width && height == screen_height) return;
    screen_width = width;
    screen_height = height;
    panel_visible = FALSE;

    if (!canvas) canvas = CreateCompatibleDC(NULL);
    BITMAPINFO info = {.bmiHeader = {sizeof info.bmiHeader, width, -height, 1, 32, BI_RGB, 0, 0, 0, 0, 0}};
    HBITMAP bitmap = CreateDIBSection(canvas, &info, DIB_RGB_COLORS, (void **)&canvas_pixels, NULL, 0);
    SelectObject(canvas, bitmap);
    if (canvas_bitmap) DeleteObject(canvas_bitmap);
    canvas_bitmap = bitmap;

    const wchar_t *name = names[3];
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        BOOL found = FALSE;
        LOGFONTW wanted = {.lfCharSet = DEFAULT_CHARSET};
        wcscpy_s(wanted.lfFaceName, LF_FACESIZE, names[i]);
        EnumFontFamiliesExW(canvas, &wanted, found_font, (LPARAM)&found, 0);
        if (found) {
            name = names[i];
            break;
        }
    }
    int size = height / 30;
    if (size < 14) size = 14;
    HFONT next = CreateFontW(-size, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                             CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, FIXED_PITCH | FF_MODERN, name);
    SelectObject(canvas, next);
    if (font) DeleteObject(font);
    font = next;
    TEXTMETRICW metric;
    GetTextMetricsW(canvas, &metric);
    cell_width = metric.tmAveCharWidth;
    cell_height = metric.tmHeight + 2;
    SetBkMode(canvas, TRANSPARENT);
}

BOOL overlay_frame(int width, int height) {
    static BOOL warned, inside;
    if (inside) return FALSE; // a script called something in the game that draws
    if (GetCurrentThreadId() != main_thread) {
        if (!warned) log_line("error: the game draws on another thread, the overlay does not work");
        warned = TRUE;
        return FALSE;
    }
    if (width > 0 && height > 0) set_screen(width, height);
    inside = TRUE;
    input_frame();
    overlay_event("frame", 0, NULL);
    inside = FALSE;
    return TRUE;
}

const Picture *overlay_panel(void) { return panel_visible ? &panel : NULL; }

static HDC work;
static HBITMAP work_bitmap;
static uint32_t *work_pixels;
static int work_width, work_height;

static void draw_scripts_gdi(HDC dc, int width, int height) {
    if (!work) work = CreateCompatibleDC(NULL);
    if (width != work_width || height != work_height) {
        BITMAPINFO info = {.bmiHeader = {sizeof info.bmiHeader, width, -height, 1, 32, BI_RGB, 0, 0, 0, 0, 0}};
        HBITMAP bitmap = CreateDIBSection(work, &info, DIB_RGB_COLORS, (void **)&work_pixels, NULL, 0);
        if (!bitmap) return;
        SelectObject(work, bitmap);
        if (work_bitmap) DeleteObject(work_bitmap);
        work_bitmap = bitmap;
        work_width = width;
        work_height = height;
    }
    BitBlt(work, 0, 0, width, height, dc, 0, 0, SRCCOPY);
    GdiFlush();
    draw_software(work_pixels, width, height);
    BitBlt(dc, 0, 0, width, height, work, 0, 0, SRCCOPY);
}

void overlay_draw_gdi(HDC dc, int width, int height) {
    if (!draw_is_empty()) draw_scripts_gdi(dc, width, height);
    if (!panel_visible) return;
    BLENDFUNCTION blend = {AC_SRC_OVER, 0, PANEL_ALPHA, 0};
    if (!GdiAlphaBlend(dc, 0, 0, panel.width, panel.height, canvas, 0, 0, panel.width, panel.height, blend))
        BitBlt(dc, 0, 0, panel.width, panel.height, canvas, 0, 0, SRCCOPY);
}

static COLORREF color_at(lua_State *L, int index, uint32_t otherwise) {
    lua_rawgeti(L, -1, index);
    uint32_t rgb = lua_isnumber(L, -1) ? (uint32_t)lua_tonumber(L, -1) : otherwise;
    lua_pop(L, 1);
    return RGB(rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF);
}

static void fill(int top, int bottom, COLORREF color) {
    RECT area = {0, top, screen_width, bottom};
    HBRUSH brush = CreateSolidBrush(color);
    FillRect(canvas, &area, brush);
    DeleteObject(brush);
}

int l_panel(lua_State *L) {
    static wchar_t text[1024];
    panel_visible = FALSE;
    if (!lua_istable(L, 1) || !canvas_pixels) return 0;

    int rows = (int)lua_objlen(L, 1), top = cell_height / 4;
    if (rows > screen_height / cell_height - 1) rows = screen_height / cell_height - 1;
    int height = top + rows * cell_height + top + 2;
    fill(0, height, RGB(24, 28, 22));
    fill(height - 2, height, RGB(213, 65, 31));
    for (int row = 1; row <= rows; row++, top += cell_height) {
        lua_rawgeti(L, 1, row);
        luaL_checktype(L, -1, LUA_TTABLE);
        lua_rawgeti(L, -1, 3);
        BOOL filled = lua_isnumber(L, -1);
        lua_pop(L, 1);
        if (filled) fill(top, top + cell_height, color_at(L, 3, 0));
        SetTextColor(canvas, color_at(L, 2, 0xECE9DC));
        lua_rawgeti(L, -1, 1);
        int length = MultiByteToWideChar(CP_UTF8, 0, luaL_checkstring(L, -1), -1, text, sizeof text / sizeof *text);
        if (length > 1) TextOutW(canvas, cell_width, top + 1, text, length - 1);
        lua_pop(L, 2);
    }
    GdiFlush();
    panel = (Picture){screen_width, height, canvas_pixels, panel.version + 1};
    panel_visible = TRUE;
    return 0;
}

int l_screen(lua_State *L) {
    lua_pushinteger(L, screen_width);
    lua_pushinteger(L, screen_height);
    lua_pushinteger(L, cell_width ? screen_width / cell_width - 2 : 0);
    lua_pushinteger(L, cell_height ? screen_height / cell_height - 1 : 0);
    return 4;
}

int l_screenshot(lua_State *L) {
    if (!MultiByteToWideChar(CP_UTF8, 0, luaL_checkstring(L, 1), -1, screenshot_path, MAX_PATH)) *screenshot_path = 0;
    return 0;
}

// Games set the same matrices for the parts of a picture without perspective, such as the HUD, so only a pair that
// belongs to a scene counts.
static float view[16], projection[16], scene[2][16];
static BOOL has_scene;

void overlay_transform(BOOL is_view, const float *matrix) {
    static const float identity[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
    if (!matrix) return;
    memcpy(is_view ? view : projection, matrix, sizeof view);
    if (projection[11] == 0 || projection[15] != 0 || !memcmp(view, identity, sizeof view)) return;
    memcpy(scene[0], view, sizeof view);
    memcpy(scene[1], projection, sizeof projection);
    has_scene = TRUE;
}

int l_transforms(lua_State *L) {
    if (!has_scene) return 0;
    lua_pushnumber(L, (uintptr_t)scene[0]);
    lua_pushnumber(L, (uintptr_t)scene[1]);
    return 2;
}

BOOL overlay_wants_screenshot(void) { return *screenshot_path != 0; }

void overlay_save_pixels(const void *pixels, int pitch, int width, int height, int green_bits) {
    FILE *file = _wfopen(screenshot_path, L"wb");
    *screenshot_path = 0;
    uint32_t *row = malloc(width * sizeof *row);
    if (!file || !row) {
        log_line("error: cannot write the screenshot");
        if (file) fclose(file);
        free(row);
        return;
    }
    BITMAPINFOHEADER info = {sizeof info, width, -height, 1, 32, BI_RGB, width * height * 4, 0, 0, 0, 0};
    BITMAPFILEHEADER head = {0x4D42, sizeof head + sizeof info + info.biSizeImage, 0, 0, sizeof head + sizeof info};
    fwrite(&head, sizeof head, 1, file);
    fwrite(&info, sizeof info, 1, file);
    for (int y = 0; y < height; y++) {
        const uint8_t *line = (const uint8_t *)pixels + (ptrdiff_t)y * pitch;
        for (int x = 0; x < width; x++) {
            if (green_bits == 8) {
                row[x] = ((const uint32_t *)line)[x] | 0xFF000000;
                continue;
            }
            uint32_t p = ((const uint16_t *)line)[x];
            uint32_t red = p >> (5 + green_bits) & 31, green = p >> 5 & ((1 << green_bits) - 1), blue = p & 31;
            row[x] = 0xFF000000 | red * 255 / 31 << 16 | green * 255 / ((1 << green_bits) - 1) << 8 | blue * 255 / 31;
        }
        fwrite(row, sizeof *row, width, file);
    }
    free(row);
    fclose(file);
}

void overlay_save_gdi(HDC dc, int width, int height) {
    void *pixels;
    HDC copy = CreateCompatibleDC(NULL);
    BITMAPINFO info = {.bmiHeader = {sizeof info.bmiHeader, width, -height, 1, 32, BI_RGB, 0, 0, 0, 0, 0}};
    HBITMAP bitmap = CreateDIBSection(copy, &info, DIB_RGB_COLORS, &pixels, NULL, 0);
    HGDIOBJ old = SelectObject(copy, bitmap);
    BitBlt(copy, 0, 0, width, height, dc, 0, 0, SRCCOPY);
    GdiFlush();
    overlay_save_pixels(pixels, width * 4, width, height, 8);
    SelectObject(copy, old);
    DeleteObject(bitmap);
    DeleteDC(copy);
}

static void attach(void) {
    d3d8_attach();
    d3d9_attach();
    ddraw_attach();
    input_attach();
}

// Some games load their graphics DLL as a plugin.
static HMODULE WINAPI hook_LoadLibraryA(LPCSTR name) {
    HMODULE module = ((__typeof__(&LoadLibraryA))original_of(LoadLibraryA))(name);
    attach();
    return module;
}

static HMODULE WINAPI hook_LoadLibraryW(LPCWSTR name) {
    HMODULE module = ((__typeof__(&LoadLibraryW))original_of(LoadLibraryW))(name);
    attach();
    return module;
}

static HMODULE WINAPI hook_LoadLibraryExA(LPCSTR name, HANDLE file, DWORD flags) {
    HMODULE module = ((__typeof__(&LoadLibraryExA))original_of(LoadLibraryExA))(name, file, flags);
    attach();
    return module;
}

static HMODULE WINAPI hook_LoadLibraryExW(LPCWSTR name, HANDLE file, DWORD flags) {
    HMODULE module = ((__typeof__(&LoadLibraryExW))original_of(LoadLibraryExW))(name, file, flags);
    attach();
    return module;
}

int l_overlay(lua_State *L) {
    luaL_checktype(L, 1, LUA_TFUNCTION);
    lua_settop(L, 1);
    handler = luaL_ref(L, LUA_REGISTRYINDEX);
    lua = L;
    attach();
    hook_function(LoadLibraryA, hook_LoadLibraryA);
    hook_function(LoadLibraryW, hook_LoadLibraryW);
    hook_function(LoadLibraryExA, hook_LoadLibraryExA);
    hook_function(LoadLibraryExW, hook_LoadLibraryExW);
    return 0;
}
