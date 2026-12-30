#define COBJMACROS
#define CINTERFACE
#include <d3d8.h>

#include "hooks.h"
#include "overlay.h"
#include "runtime.h"

#define PANEL_FVF (D3DFVF_XYZRHW | D3DFVF_DIFFUSE | D3DFVF_TEX1)
typedef struct {
    float x, y, z, rhw;
    DWORD color;
    float u, v;
} Vertex;

static IDirect3DDevice8 *texture_device;
static IDirect3DTexture8 *texture;
static int texture_width, texture_height;
static unsigned texture_version;

static BOOL update_texture(IDirect3DDevice8 *device, const Panel *panel) {
    if (texture && (texture_device != device || texture_width < panel->width || texture_height < panel->height)) {
        if (texture_device == device) IDirect3DTexture8_Release(texture);
        texture = NULL;
    }
    if (!texture) {
        for (texture_width = 256; texture_width < panel->width;) texture_width *= 2;
        for (texture_height = 256; texture_height < panel->height;) texture_height *= 2;
        // The memory that Direct3D manages survives a reset of the device.
        if (FAILED(IDirect3DDevice8_CreateTexture(device, texture_width, texture_height, 1, 0, D3DFMT_X8R8G8B8,
                                                  D3DPOOL_MANAGED, &texture)))
            return FALSE;
        texture_device = device;
        texture_version = panel->version - 1;
    }
    if (texture_version == panel->version) return TRUE;
    D3DLOCKED_RECT locked;
    RECT area = {0, 0, panel->width, panel->height};
    if (FAILED(IDirect3DTexture8_LockRect(texture, 0, &locked, &area, 0))) return FALSE;
    for (int y = 0; y < panel->height; y++)
        memcpy((uint8_t *)locked.pBits + y * locked.Pitch, panel->pixels + y * panel->width, panel->width * 4);
    IDirect3DTexture8_UnlockRect(texture, 0);
    texture_version = panel->version;
    return TRUE;
}

static void draw(IDirect3DDevice8 *device, IDirect3DSurface8 *target, const Panel *panel) {
    static const DWORD states[][2] = {
        {D3DRS_ZENABLE, FALSE}, {D3DRS_ZWRITEENABLE, FALSE}, {D3DRS_ALPHATESTENABLE, FALSE},
        {D3DRS_CULLMODE, D3DCULL_NONE}, {D3DRS_FILLMODE, D3DFILL_SOLID}, {D3DRS_FOGENABLE, FALSE},
        {D3DRS_STENCILENABLE, FALSE}, {D3DRS_LIGHTING, FALSE}, {D3DRS_CLIPPING, TRUE},
        {D3DRS_COLORWRITEENABLE, 0xF}, {D3DRS_ALPHABLENDENABLE, TRUE}, {D3DRS_BLENDOP, D3DBLENDOP_ADD},
        {D3DRS_SRCBLEND, D3DBLEND_SRCALPHA}, {D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA},
    };
    static const DWORD stages[][3] = {
        {0, D3DTSS_COLOROP, D3DTOP_SELECTARG1}, {0, D3DTSS_COLORARG1, D3DTA_TEXTURE},
        {0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG1}, {0, D3DTSS_ALPHAARG1, D3DTA_DIFFUSE},
        {0, D3DTSS_TEXCOORDINDEX, 0}, {0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE},
        {0, D3DTSS_MINFILTER, D3DTEXF_POINT}, {0, D3DTSS_MAGFILTER, D3DTEXF_POINT}, {0, D3DTSS_MIPFILTER, D3DTEXF_NONE},
        {1, D3DTSS_COLOROP, D3DTOP_DISABLE}, {1, D3DTSS_ALPHAOP, D3DTOP_DISABLE},
    };
    DWORD saved;
    IDirect3DSurface8 *old_target = NULL, *old_depth = NULL;
    if (!update_texture(device, panel) || FAILED(IDirect3DDevice8_CreateStateBlock(device, D3DSBT_ALL, &saved))) return;
    IDirect3DDevice8_GetRenderTarget(device, &old_target);
    IDirect3DDevice8_GetDepthStencilSurface(device, &old_depth);
    if (old_target != target) IDirect3DDevice8_SetRenderTarget(device, target, NULL);

    if (SUCCEEDED(IDirect3DDevice8_BeginScene(device))) {
        D3DVIEWPORT8 view = {0, 0, panel->width, panel->height, 0, 1};
        IDirect3DDevice8_SetViewport(device, &view);
        for (size_t i = 0; i < sizeof states / sizeof *states; i++)
            IDirect3DDevice8_SetRenderState(device, states[i][0], states[i][1]);
        for (size_t i = 0; i < sizeof stages / sizeof *stages; i++)
            IDirect3DDevice8_SetTextureStageState(device, stages[i][0], stages[i][1], stages[i][2]);
        IDirect3DDevice8_SetPixelShader(device, 0);
        IDirect3DDevice8_SetVertexShader(device, PANEL_FVF);
        IDirect3DDevice8_SetTexture(device, 0, (IDirect3DBaseTexture8 *)texture);

        // A pixel's center is at .5 in the texture but at .0 on the screen.
        float right = panel->width - .5f, bottom = panel->height - .5f;
        float u = (float)panel->width / texture_width, v = (float)panel->height / texture_height;
        DWORD color = PANEL_ALPHA << 24 | 0xFFFFFF;
        Vertex corners[4] = {{-.5f, -.5f, 0, 1, color, 0, 0}, {right, -.5f, 0, 1, color, u, 0},
                             {-.5f, bottom, 0, 1, color, 0, v}, {right, bottom, 0, 1, color, u, v}};
        IDirect3DDevice8_DrawPrimitiveUP(device, D3DPT_TRIANGLESTRIP, 2, corners, sizeof *corners);
        IDirect3DDevice8_EndScene(device);
    }
    if (old_target && old_target != target) IDirect3DDevice8_SetRenderTarget(device, old_target, old_depth);
    if (old_target) IDirect3DSurface8_Release(old_target);
    if (old_depth) IDirect3DSurface8_Release(old_depth);
    IDirect3DDevice8_ApplyStateBlock(device, saved);
    IDirect3DDevice8_DeleteStateBlock(device, saved);
}

static void save(IDirect3DDevice8 *device, IDirect3DSurface8 *back, const D3DSURFACE_DESC *desc) {
    IDirect3DSurface8 *copy = NULL;
    D3DLOCKED_RECT locked;
    if (FAILED(IDirect3DDevice8_CreateImageSurface(device, desc->Width, desc->Height, desc->Format, &copy))) return;
    if (SUCCEEDED(IDirect3DDevice8_CopyRects(device, back, NULL, 0, copy, NULL)) &&
        SUCCEEDED(IDirect3DSurface8_LockRect(copy, &locked, NULL, D3DLOCK_READONLY))) {
        int green = desc->Format == D3DFMT_R5G6B5 ? 6 : desc->Format == D3DFMT_X1R5G5B5 || desc->Format == D3DFMT_A1R5G5B5 ? 5 : 8;
        overlay_save_pixels(locked.pBits, locked.Pitch, desc->Width, desc->Height, green);
        IDirect3DSurface8_UnlockRect(copy);
    }
    IDirect3DSurface8_Release(copy);
}

static HRESULT STDMETHODCALLTYPE hook_Present(IDirect3DDevice8 *device, const RECT *from, const RECT *to, HWND window,
                                              const RGNDATA *dirty) {
    IDirect3DSurface8 *back = NULL;
    D3DSURFACE_DESC desc;
    if (SUCCEEDED(IDirect3DDevice8_GetBackBuffer(device, 0, D3DBACKBUFFER_TYPE_MONO, &back))) {
        if (SUCCEEDED(IDirect3DSurface8_GetDesc(back, &desc)) && overlay_frame(desc.Width, desc.Height)) {
            if (overlay_panel()) draw(device, back, overlay_panel());
            if (overlay_wants_screenshot()) save(device, back, &desc);
        }
        IDirect3DSurface8_Release(back);
    }
    return ORIGINAL(device, Present)(device, from, to, window, dirty);
}

static HRESULT STDMETHODCALLTYPE hook_CreateDevice(IDirect3D8 *d3d, UINT adapter, D3DDEVTYPE type, HWND focus,
                                                   DWORD flags, D3DPRESENT_PARAMETERS *parameters,
                                                   IDirect3DDevice8 **device) {
    HRESULT result = ORIGINAL(d3d, CreateDevice)(d3d, adapter, type, focus, flags, parameters, device);
    if (SUCCEEDED(result)) HOOK_METHOD(*device, Present, hook_Present);
    return result;
}

static IDirect3D8 *WINAPI hook_Direct3DCreate8(UINT version) {
    void *target = (void *)GetProcAddress(GetModuleHandleW(L"d3d8.dll"), "Direct3DCreate8");
    IDirect3D8 *d3d = ((IDirect3D8 * (WINAPI *)(UINT)) original_of(target))(version);
    if (d3d) HOOK_METHOD(d3d, CreateDevice, hook_CreateDevice);
    return d3d;
}

void d3d8_attach(void) {
    static BOOL done;
    if (!done) done = hook_export(L"d3d8.dll", "Direct3DCreate8", hook_Direct3DCreate8);
}
