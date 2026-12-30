#pragma once

#include <stdint.h>
#include <windows.h>

#include "lua.h"

// Draws a panel of text over the game and runs Lua once per frame. d3d8.c, d3d9.c and ddraw.c hook the functions that
// show a finished picture and call overlay_frame before that.

typedef struct {
    int width, height;
    const uint32_t *pixels; // XRGB, from top to bottom, without gaps
    unsigned version;       // changes with the content
} Panel;

enum { PANEL_ALPHA = 0xE0 };

// core.overlay(handler): handler("frame"), handler("key", virtual key) and handler("char", UTF-8 text)
int l_overlay(lua_State *L);
// core.panel({{text, color, background}, ...}), or core.panel() to hide it
int l_panel(lua_State *L);
// core.screen() -> width and height of the picture, columns and rows of text on it
int l_screen(lua_State *L);
// core.screenshot(path): saves the next picture as a BMP file
int l_screenshot(lua_State *L);

// Runs the frame handler. Returns FALSE on any other thread than the main one, where nothing may be drawn.
BOOL overlay_frame(int width, int height);
// The panel for this picture, or NULL.
const Panel *overlay_panel(void);

// Copies the panel onto a device context, for APIs that have one.
void overlay_draw_gdi(HDC dc);
// Writes the screenshot that a script asked for, from a context or from 16- or 32-bit pixels.
BOOL overlay_wants_screenshot(void);
void overlay_save_gdi(HDC dc, int width, int height);
void overlay_save_pixels(const void *pixels, int pitch, int width, int height, int green_bits);

// Calls the Lua handler. The text can be NULL.
void overlay_event(const char *event, int number, const char *text);

// Hook the functions of an API, if its DLL is loaded and that did not happen before.
void d3d8_attach(void);
void d3d9_attach(void);
void ddraw_attach(void);

// input.c
void input_attach(void);
void input_frame(void); // passes key presses on to Lua
// core.capture(on): the keyboard belongs to the script and not to the game
int l_capture(lua_State *L);
