#include <stdlib.h>
#include <string.h>

#include "lauxlib.h"
#include "overlay.h"
#include "runtime.h"

// Everything that scripts draw is a list of rectangles with colors. A letter is a rectangle that shows its place in one
// large picture, so a whole user interface goes to the graphics card at once.

enum { ATLAS_SIZE = 1024, MAX_QUADS = 4096, MAX_GLYPHS = 4096, MAX_FONTS = 16, MAX_TEXT = 1024 };

typedef struct {
    float left, top, right, bottom;
    int x, y; // in the atlas
    uint32_t top_color, bottom_color;
} Quad;

typedef struct {
    uint32_t key; // 0 for a free place
    short x, y, width, height, left, top, advance;
} Glyph;

static uint32_t *atlas_pixels;
static Picture atlas = {ATLAS_SIZE, ATLAS_SIZE, NULL, 0};
static int pen_x, pen_y, row_height, glyph_count;
static BOOL atlas_full;
static Glyph glyphs[MAX_GLYPHS];
static struct {
    int size;
    BOOL bold;
    HFONT handle;
    int ascent;
} fonts[MAX_FONTS];
static HDC font_dc;

static Quad quads[MAX_QUADS];
static int quad_count;
static Vertex vertices[MAX_QUADS * 6];

static BOOL prepare(void) {
    if (!atlas_pixels) {
        atlas_pixels = malloc(ATLAS_SIZE * ATLAS_SIZE * sizeof *atlas_pixels);
        font_dc = CreateCompatibleDC(NULL);
        atlas_full = TRUE;
    }
    if (!atlas_pixels || !font_dc) return FALSE;
    // The letters of this picture stay where they are until it is drawn.
    if (atlas_full && !quad_count) {
        memset(atlas_pixels, 0, ATLAS_SIZE * ATLAS_SIZE * sizeof *atlas_pixels);
        memset(glyphs, 0, sizeof glyphs);
        *atlas_pixels = 0xFFFFFFFF; // for rectangles without a letter
        atlas.pixels = atlas_pixels;
        atlas.version++;
        pen_x = pen_y = 2;
        row_height = glyph_count = 0;
        atlas_full = FALSE;
    }
    return TRUE;
}

static int font_of(int size, BOOL bold) {
    int i = 0;
    while (i < MAX_FONTS - 1 && fonts[i].handle && (fonts[i].size != size || fonts[i].bold != bold)) i++;
    if (fonts[i].handle && (fonts[i].size != size || fonts[i].bold != bold)) {
        DeleteObject(fonts[i].handle);
        fonts[i].handle = NULL;
    }
    if (!fonts[i].handle) {
        fonts[i].size = size;
        fonts[i].bold = bold;
        fonts[i].handle = CreateFontW(-size, 0, 0, 0, bold ? FW_BOLD : FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                      OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
                                      VARIABLE_PITCH | FF_SWISS, L"Tahoma");
        TEXTMETRICW metric = {0};
        SelectObject(font_dc, fonts[i].handle);
        GetTextMetricsW(font_dc, &metric);
        fonts[i].ascent = metric.tmAscent;
    }
    return i;
}

static const Glyph *glyph_of(int font, wchar_t letter) {
    static BYTE bitmap[256 * 256];
    static const MAT2 identity = {{0, 1}, {0, 0}, {0, 0}, {0, 1}};
    uint32_t key = (uint32_t)fonts[font].size << 17 | (uint32_t)fonts[font].bold << 16 | letter;
    uint32_t place = key * 2654435761u % MAX_GLYPHS;
    while (glyphs[place].key && glyphs[place].key != key) place = (place + 1) % MAX_GLYPHS;
    if (glyphs[place].key) return &glyphs[place];

    GLYPHMETRICS metric;
    SelectObject(font_dc, fonts[font].handle);
    DWORD bytes = GetGlyphOutlineW(font_dc, letter, GGO_GRAY8_BITMAP, &metric, sizeof bitmap, bitmap, &identity);
    if (bytes == GDI_ERROR) { // Wine says that for letters without a picture, such as a space
        SIZE size = {0};
        GetTextExtentPoint32W(font_dc, &letter, 1, &size);
        metric = (GLYPHMETRICS){.gmCellIncX = size.cx};
        bytes = 0;
    }
    int width = bytes ? (int)metric.gmBlackBoxX : 0, height = bytes ? (int)metric.gmBlackBoxY : 0;
    if (pen_x + width >= ATLAS_SIZE) {
        pen_x = 2;
        pen_y += row_height + 1;
        row_height = 0;
    }
    if (pen_y + height >= ATLAS_SIZE || glyph_count > MAX_GLYPHS / 2) {
        atlas_full = TRUE;
        return NULL;
    }
    for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++) {
            uint32_t alpha = bitmap[y * ((width + 3) & ~3) + x] * 255 / 64;
            atlas_pixels[(pen_y + y) * ATLAS_SIZE + pen_x + x] = alpha << 24 | 0xFFFFFF;
        }
    glyphs[place] = (Glyph){key, pen_x, pen_y, width, height, metric.gmptGlyphOrigin.x,
                            fonts[font].ascent - metric.gmptGlyphOrigin.y, metric.gmCellIncX};
    pen_x += width + 1;
    if (height > row_height) row_height = height;
    glyph_count++;
    atlas.version++;
    return &glyphs[place];
}

static uint32_t color_of(lua_State *L, int index, uint32_t otherwise) {
    return lua_isnoneornil(L, index) ? otherwise : (uint32_t)(int64_t)luaL_checknumber(L, index);
}

int l_rectangle(lua_State *L) {
    float x = (float)luaL_checknumber(L, 1), y = (float)luaL_checknumber(L, 2);
    float width = (float)luaL_checknumber(L, 3), height = (float)luaL_checknumber(L, 4);
    uint32_t top = color_of(L, 5, 0xFFFFFFFF), bottom = color_of(L, 6, top);
    if (prepare() && quad_count < MAX_QUADS && width > 0 && height > 0)
        quads[quad_count++] = (Quad){x, y, x + width, y + height, -1, -1, top, bottom};
    return 0;
}

// Draws a text, or only measures it if there is no place for it. Returns the width.
static int put_text(lua_State *L, int text_index, int size_index, const float *place, uint32_t color) {
    static wchar_t text[MAX_TEXT];
    const char *utf8 = luaL_checkstring(L, text_index);
    int size = luaL_checkint(L, size_index);
    BOOL bold = lua_toboolean(L, size_index + 1);
    luaL_argcheck(L, size >= 4 && size <= 200, size_index, "size is from 4 to 200");
    if (!prepare()) return 0;
    int length = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, text, MAX_TEXT) - 1, font = font_of(size, bold), width = 0;
    for (int i = 0; i < length; i++) {
        const Glyph *g = glyph_of(font, text[i]);
        if (!g) continue;
        if (place && g->width && quad_count < MAX_QUADS) {
            float x = place[0] + width + g->left, y = place[1] + g->top;
            quads[quad_count++] = (Quad){x, y, x + g->width, y + g->height, g->x, g->y, color, color};
        }
        width += g->advance;
    }
    return width;
}

int l_text(lua_State *L) {
    // Whole pixels, because the letters have no others.
    float place[2] = {(float)(int)luaL_checknumber(L, 1), (float)(int)luaL_checknumber(L, 2)};
    lua_pushinteger(L, put_text(L, 3, 4, place, color_of(L, 6, 0xFFFFFFFF)));
    return 1;
}

int l_text_width(lua_State *L) {
    lua_pushinteger(L, put_text(L, 1, 2, NULL, 0));
    return 1;
}

const Picture *draw_atlas(void) { return &atlas; }
BOOL draw_is_empty(void) { return !quad_count; }
void draw_clear(void) { quad_count = 0; }

int draw_vertices(const Vertex **list) {
    Vertex *v = vertices;
    for (const Quad *q = quads; q < quads + quad_count; q++) {
        BOOL plain = q->x < 0;
        // A pixel's center is at .5 in the texture but at .0 on the screen.
        float left = q->left - .5f, top = q->top - .5f, right = q->right - .5f, bottom = q->bottom - .5f;
        float u0 = plain ? .5f / ATLAS_SIZE : (float)q->x / ATLAS_SIZE, v0 = plain ? u0 : (float)q->y / ATLAS_SIZE;
        float u1 = plain ? u0 : u0 + (q->right - q->left) / ATLAS_SIZE, v1 = plain ? v0 : v0 + (q->bottom - q->top) / ATLAS_SIZE;
        Vertex corners[4] = {{left, top, 0, 1, q->top_color, u0, v0}, {right, top, 0, 1, q->top_color, u1, v0},
                             {left, bottom, 0, 1, q->bottom_color, u0, v1}, {right, bottom, 0, 1, q->bottom_color, u1, v1}};
        static const int order[6] = {0, 1, 2, 2, 1, 3};
        for (int i = 0; i < 6; i++) *v++ = corners[order[i]];
    }
    *list = vertices;
    return (int)(v - vertices);
}

static uint32_t mix(uint32_t from, uint32_t to, uint32_t part) { // part is from 0 to 255
    uint32_t result = 0;
    for (int shift = 0; shift < 32; shift += 8) {
        uint32_t a = from >> shift & 0xFF, b = to >> shift & 0xFF;
        result |= (a * (255 - part) + b * part + 127) / 255 << shift;
    }
    return result;
}

void draw_software(uint32_t *pixels, int width, int height) {
    for (const Quad *q = quads; q < quads + quad_count; q++) {
        int left = (int)q->left, top = (int)q->top, right = (int)q->right, bottom = (int)q->bottom;
        for (int y = max(top, 0); y < min(bottom, height); y++) {
            uint32_t color = mix(q->top_color, q->bottom_color, (y - top) * 255 / max(bottom - top, 1));
            for (int x = max(left, 0); x < min(right, width); x++) {
                uint32_t alpha = color >> 24;
                if (q->x >= 0) alpha = alpha * (atlas_pixels[(q->y + y - top) * ATLAS_SIZE + q->x + x - left] >> 24) / 255;
                if (alpha) pixels[y * width + x] = mix(pixels[y * width + x], color, alpha);
            }
        }
    }
}
