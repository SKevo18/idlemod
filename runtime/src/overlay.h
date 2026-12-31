#pragma once

#include <stdint.h>
#include <windows.h>

#include "lua.h"

// Draws a panel of text over the game and runs Lua once per frame. d3d8.c, d3d9.c and ddraw.c hook the functions that
// show a finished picture and call overlay_frame before that.

typedef struct {
    int width, height;
    const uint32_t *pixels; // from top to bottom, without gaps
    unsigned version;       // changes with the content
} Picture;

enum { PANEL_ALPHA = 0xE0 };

// core.overlay(handler): handler("frame"), handler("key", virtual key) and handler("char", UTF-8 text)
int l_overlay(lua_State *L);
// core.panel({{text, color, background}, ...}), or core.panel() to hide it
int l_panel(lua_State *L);
// core.screen() -> width and height of the picture, columns and rows of text on it
int l_screen(lua_State *L);
// core.transforms() -> addresses of the view and the projection, 16 floats each, that the game used last for a picture
// with perspective, or nothing
int l_transforms(lua_State *L);
// core.screenshot(path): saves the next picture as a BMP file
int l_screenshot(lua_State *L);

// Runs the frame handler. Returns FALSE on any other thread than the main one, where nothing may be drawn.
BOOL overlay_frame(int width, int height);
// The panel for this picture, or NULL. Its pixels are XRGB.
const Picture *overlay_panel(void);
// Direct3D tells here about each new matrix of the game.
void overlay_transform(BOOL is_view, const float *matrix);

// Draws everything onto a device context, for APIs that have one.
void overlay_draw_gdi(HDC dc, int width, int height);
// Writes the screenshot that a script asked for, from a context or from 16- or 32-bit pixels.
BOOL overlay_wants_screenshot(void);
void overlay_save_gdi(HDC dc, int width, int height);
void overlay_save_pixels(const void *pixels, int pitch, int width, int height, int green_bits);

// Calls the Lua handler. The text can be NULL.
void overlay_event(const char *event, int number, const char *text);

// draw.c: the drawings of scripts, which are below the panel. They stay until draw_clear, which every API calls after it
// used them.
// core.rectangle(x, y, width, height, ARGB color, color at the bottom)
int l_rectangle(lua_State *L);
// core.text(x, y, text, size, bold, ARGB color) -> width
int l_text(lua_State *L);
// core.text_width(text, size, bold)
int l_text_width(lua_State *L);

typedef struct {
    float x, y, z, rhw;
    DWORD color;
    float u, v;
} Vertex; // the same in Direct3D 8 and 9

BOOL draw_is_empty(void);
void draw_clear(void);
// The picture with the letters, ARGB.
const Picture *draw_atlas(void);
// Triangles that show parts of the atlas, multiplied with their color. Returns the number of vertices.
int draw_vertices(const Vertex **list);
// Draws onto XRGB pixels.
void draw_software(uint32_t *pixels, int width, int height);

// Hook the functions of an API, if its DLL is loaded and that did not happen before.
void d3d8_attach(void);
void d3d9_attach(void);
void ddraw_attach(void);

// input.c
void input_attach(void);
void input_frame(void); // passes key presses on to Lua
// core.capture(on): the keyboard belongs to the script and not to the game
int l_capture(lua_State *L);
// core.watch(virtual key): the script also hears about this key while the game has the keyboard
int l_watch(lua_State *L);
