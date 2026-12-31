#define COBJMACROS
#define CINTERFACE
#include <initguid.h>
#include <ddraw.h>

#include "hooks.h"
#include "overlay.h"
#include "runtime.h"

// The five versions of a surface have the methods that are hooked here at the same place and with the same arguments,
// so version 7 stands for all of them. Everything else goes through a real version 7.

static __thread int showing; // the implementation of a method can call another version of the same method

static IDirectDrawSurface7 *version7(void *surface) {
    IDirectDrawSurface7 *result = NULL;
    IDirectDrawSurface7 *any = surface;
    if (surface) IDirectDrawSurface7_QueryInterface(any, &IID_IDirectDrawSurface7, (void **)&result);
    return result;
}

// Games copy hundreds of pictures per frame, so this is the only question for most of them.
static BOOL is_primary(IDirectDrawSurface7 *surface) {
    DDSCAPS2 caps = {0};
    return SUCCEEDED(IDirectDrawSurface7_GetCaps(surface, &caps)) && (caps.dwCaps & DDSCAPS_PRIMARYSURFACE);
}

// What the overlay covers on a surface that the game keeps for its next picture.
static HDC kept;
static HBITMAP kept_bitmap;
static int kept_width, kept_height;

static void keep(HDC dc, const RECT *area, int height) {
    int width = area->right - area->left;
    if (!kept || width > kept_width || height > kept_height) {
        if (!kept) kept = CreateCompatibleDC(NULL);
        HBITMAP bitmap = CreateCompatibleBitmap(dc, width, height);
        SelectObject(kept, bitmap);
        if (kept_bitmap) DeleteObject(kept_bitmap);
        kept_bitmap = bitmap;
        kept_width = width;
        kept_height = height;
    }
    BitBlt(kept, 0, 0, width, height, dc, area->left, area->top, SRCCOPY);
}

// Draws on a picture just before the game shows it. Returns the height of what has to be restored afterwards.
static int before_show(IDirectDrawSurface7 *surface, const RECT *area, BOOL restore) {
    HDC dc;
    int width = area->right - area->left, height = area->bottom - area->top, covered = 0;
    if (!overlay_frame(width, height)) return 0;
    BOOL has_drawings = !draw_is_empty(), visible = overlay_panel() || has_drawings;
    if ((!visible && !overlay_wants_screenshot()) || FAILED(IDirectDrawSurface7_GetDC(surface, &dc))) {
        draw_clear();
        return 0;
    }
    if (visible) {
        if (restore) keep(dc, area, covered = has_drawings ? height : overlay_panel()->height);
        SetViewportOrgEx(dc, area->left, area->top, NULL);
        overlay_draw_gdi(dc, width, height);
        draw_clear();
    }
    if (overlay_wants_screenshot()) {
        SetViewportOrgEx(dc, area->left, area->top, NULL);
        overlay_save_gdi(dc, width, height);
    }
    SetViewportOrgEx(dc, 0, 0, NULL);
    IDirectDrawSurface7_ReleaseDC(surface, dc);
    return covered;
}

static void after_show(IDirectDrawSurface7 *surface, const RECT *area, int covered) {
    HDC dc;
    if (!covered || FAILED(IDirectDrawSurface7_GetDC(surface, &dc))) return;
    BitBlt(dc, area->left, area->top, area->right - area->left, covered, kept, 0, 0, SRCCOPY);
    IDirectDrawSurface7_ReleaseDC(surface, dc);
}

static BOOL whole_area(IDirectDrawSurface7 *surface, RECT *area) {
    DDSURFACEDESC2 desc = {.dwSize = sizeof desc};
    if (FAILED(IDirectDrawSurface7_GetSurfaceDesc(surface, &desc))) return FALSE;
    *area = (RECT){0, 0, desc.dwWidth, desc.dwHeight};
    return TRUE;
}

static HRESULT STDMETHODCALLTYPE hook_Flip(IDirectDrawSurface7 *surface, IDirectDrawSurface7 *target, DWORD flags) {
    IDirectDrawSurface7 *front, *back = NULL;
    if (!showing++ && (front = version7(surface))) {
        DDSCAPS2 wanted = {.dwCaps = DDSCAPS_BACKBUFFER};
        RECT area;
        if (target) back = version7(target);
        else if (FAILED(IDirectDrawSurface7_GetAttachedSurface(front, &wanted, &back))) back = NULL;
        if (back && whole_area(back, &area)) before_show(back, &area, FALSE);
        if (back) IDirectDrawSurface7_Release(back);
        IDirectDrawSurface7_Release(front);
    }
    HRESULT result = ORIGINAL(surface, Flip)(surface, target, flags);
    showing--;
    return result;
}

// A copy to the screen is a frame if it is large. Returns a surface to restore, or NULL.
static IDirectDrawSurface7 *before_copy(IDirectDrawSurface7 *surface, IDirectDrawSurface7 *source, const RECT *from,
                                        RECT *area, int *covered) {
    IDirectDrawSurface7 *picture = is_primary(surface) ? version7(source) : NULL;
    if (!picture) return NULL;
    BOOL known = from ? (*area = *from, TRUE) : whole_area(picture, area);
    if (known && area->right - area->left >= 320 && area->bottom - area->top >= 200)
        *covered = before_show(picture, area, TRUE);
    return picture;
}

static HRESULT STDMETHODCALLTYPE hook_Blt(IDirectDrawSurface7 *surface, RECT *to, IDirectDrawSurface7 *source,
                                          RECT *from, DWORD flags, DDBLTFX *effects) {
    RECT area;
    int covered = 0;
    IDirectDrawSurface7 *picture = !showing++ && source ? before_copy(surface, source, from, &area, &covered) : NULL;
    HRESULT result = ORIGINAL(surface, Blt)(surface, to, source, from, flags, effects);
    if (picture) {
        after_show(picture, &area, covered);
        IDirectDrawSurface7_Release(picture);
    }
    showing--;
    return result;
}

static HRESULT STDMETHODCALLTYPE hook_BltFast(IDirectDrawSurface7 *surface, DWORD x, DWORD y,
                                              IDirectDrawSurface7 *source, RECT *from, DWORD flags) {
    RECT area;
    int covered = 0;
    IDirectDrawSurface7 *picture = !showing++ && source ? before_copy(surface, source, from, &area, &covered) : NULL;
    HRESULT result = ORIGINAL(surface, BltFast)(surface, x, y, source, from, flags);
    if (picture) {
        after_show(picture, &area, covered);
        IDirectDrawSurface7_Release(picture);
    }
    showing--;
    return result;
}

// A small surface of our own has the methods that every surface of the game has.
void ddraw_attach(void) {
    static BOOL done;
    static const IID *const versions[] = {&IID_IDirectDrawSurface, &IID_IDirectDrawSurface2, &IID_IDirectDrawSurface3,
                                          &IID_IDirectDrawSurface4, &IID_IDirectDrawSurface7};
    HMODULE module = GetModuleHandleW(L"ddraw.dll");
    if (done || !module) return;
    done = TRUE;
    HRESULT(WINAPI * create)(GUID *, void **, REFIID, IUnknown *) =
        (__typeof__(create))(void *)GetProcAddress(module, "DirectDrawCreateEx");
    IDirectDraw7 *ddraw = NULL;
    IDirectDrawSurface7 *surface = NULL, *other;
    DDSURFACEDESC2 desc = {.dwSize = sizeof desc, .dwFlags = DDSD_CAPS | DDSD_WIDTH | DDSD_HEIGHT, .dwWidth = 8, .dwHeight = 8};
    desc.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_SYSTEMMEMORY;
    if (create && SUCCEEDED(create(NULL, (void **)&ddraw, &IID_IDirectDraw7, NULL)) &&
        SUCCEEDED(IDirectDraw7_SetCooperativeLevel(ddraw, NULL, DDSCL_NORMAL)) &&
        SUCCEEDED(IDirectDraw7_CreateSurface(ddraw, &desc, &surface, NULL))) {
        for (size_t i = 0; i < sizeof versions / sizeof *versions; i++) {
            if (FAILED(IDirectDrawSurface7_QueryInterface(surface, versions[i], (void **)&other))) continue;
            HOOK_METHOD(other, Flip, hook_Flip);
            HOOK_METHOD(other, Blt, hook_Blt);
            HOOK_METHOD(other, BltFast, hook_BltFast);
            IDirectDrawSurface7_Release(other);
        }
    } else log_line("error: cannot look into DirectDraw, the overlay does not work");
    if (surface) IDirectDrawSurface7_Release(surface);
    if (ddraw) IDirectDraw7_Release(ddraw);
}
