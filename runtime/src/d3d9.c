#define COBJMACROS
#define CINTERFACE
#include <d3d9.h>

#include "hooks.h"
#include "overlay.h"
#include "runtime.h"

#define PANEL_FVF (D3DFVF_XYZRHW | D3DFVF_DIFFUSE | D3DFVF_TEX1)
typedef struct {
    float x, y, z, rhw;
    DWORD color;
    float u, v;
} Vertex;

static IDirect3DDevice9 *texture_device;
static IDirect3DTexture9 *texture;
static int texture_width, texture_height;
static unsigned texture_version;

static BOOL update_texture(IDirect3DDevice9 *device, const Panel *panel) {
    if (texture && (texture_device != device || texture_width < panel->width || texture_height < panel->height)) {
        if (texture_device == device) IDirect3DTexture9_Release(texture);
        texture = NULL;
    }
    if (!texture) {
        for (texture_width = 256; texture_width < panel->width;) texture_width *= 2;
        for (texture_height = 256; texture_height < panel->height;) texture_height *= 2;
        // The memory that Direct3D manages survives a reset of the device.
        if (FAILED(IDirect3DDevice9_CreateTexture(device, texture_width, texture_height, 1, 0, D3DFMT_X8R8G8B8,
                                                  D3DPOOL_MANAGED, &texture, NULL)) &&
            FAILED(IDirect3DDevice9_CreateTexture(device, texture_width, texture_height, 1, D3DUSAGE_DYNAMIC,
                                                  D3DFMT_X8R8G8B8, D3DPOOL_DEFAULT, &texture, NULL)))
            return FALSE;
        texture_device = device;
        texture_version = panel->version - 1;
    }
    if (texture_version == panel->version) return TRUE;
    D3DLOCKED_RECT locked;
    RECT area = {0, 0, panel->width, panel->height};
    if (FAILED(IDirect3DTexture9_LockRect(texture, 0, &locked, &area, 0))) return FALSE;
    for (int y = 0; y < panel->height; y++)
        memcpy((uint8_t *)locked.pBits + y * locked.Pitch, panel->pixels + y * panel->width, panel->width * 4);
    IDirect3DTexture9_UnlockRect(texture, 0);
    texture_version = panel->version;
    return TRUE;
}

static void draw(IDirect3DDevice9 *device, IDirect3DSurface9 *target, const Panel *panel) {
    static const DWORD states[][2] = {
        {D3DRS_ZENABLE, FALSE}, {D3DRS_ZWRITEENABLE, FALSE}, {D3DRS_ALPHATESTENABLE, FALSE},
        {D3DRS_CULLMODE, D3DCULL_NONE}, {D3DRS_FILLMODE, D3DFILL_SOLID}, {D3DRS_FOGENABLE, FALSE},
        {D3DRS_STENCILENABLE, FALSE}, {D3DRS_LIGHTING, FALSE}, {D3DRS_CLIPPING, TRUE},
        {D3DRS_SCISSORTESTENABLE, FALSE}, {D3DRS_COLORWRITEENABLE, 0xF}, {D3DRS_SRGBWRITEENABLE, FALSE},
        {D3DRS_ALPHABLENDENABLE, TRUE}, {D3DRS_BLENDOP, D3DBLENDOP_ADD}, {D3DRS_SRCBLEND, D3DBLEND_SRCALPHA},
        {D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA}, {D3DRS_SEPARATEALPHABLENDENABLE, FALSE},
    };
    IDirect3DStateBlock9 *saved = NULL;
    IDirect3DSurface9 *old_target = NULL;
    if (!update_texture(device, panel) || FAILED(IDirect3DDevice9_CreateStateBlock(device, D3DSBT_ALL, &saved))) return;
    IDirect3DDevice9_GetRenderTarget(device, 0, &old_target);
    if (old_target != target) IDirect3DDevice9_SetRenderTarget(device, 0, target);

    if (SUCCEEDED(IDirect3DDevice9_BeginScene(device))) {
        D3DVIEWPORT9 view = {0, 0, panel->width, panel->height, 0, 1};
        IDirect3DDevice9_SetViewport(device, &view);
        for (size_t i = 0; i < sizeof states / sizeof *states; i++)
            IDirect3DDevice9_SetRenderState(device, states[i][0], states[i][1]);
        IDirect3DDevice9_SetVertexShader(device, NULL);
        IDirect3DDevice9_SetPixelShader(device, NULL);
        IDirect3DDevice9_SetFVF(device, PANEL_FVF);
        IDirect3DDevice9_SetTexture(device, 0, (IDirect3DBaseTexture9 *)texture);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_COLOROP, D3DTOP_SELECTARG1);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_COLORARG1, D3DTA_TEXTURE);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG1);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_ALPHAARG1, D3DTA_DIFFUSE);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_TEXCOORDINDEX, 0);
        IDirect3DDevice9_SetTextureStageState(device, 0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE);
        IDirect3DDevice9_SetTextureStageState(device, 1, D3DTSS_COLOROP, D3DTOP_DISABLE);
        IDirect3DDevice9_SetTextureStageState(device, 1, D3DTSS_ALPHAOP, D3DTOP_DISABLE);
        IDirect3DDevice9_SetSamplerState(device, 0, D3DSAMP_MINFILTER, D3DTEXF_POINT);
        IDirect3DDevice9_SetSamplerState(device, 0, D3DSAMP_MAGFILTER, D3DTEXF_POINT);
        IDirect3DDevice9_SetSamplerState(device, 0, D3DSAMP_MIPFILTER, D3DTEXF_NONE);
        IDirect3DDevice9_SetSamplerState(device, 0, D3DSAMP_SRGBTEXTURE, FALSE);

        // A pixel's center is at .5 in the texture but at .0 on the screen.
        float right = panel->width - .5f, bottom = panel->height - .5f;
        float u = (float)panel->width / texture_width, v = (float)panel->height / texture_height;
        DWORD color = PANEL_ALPHA << 24 | 0xFFFFFF;
        Vertex corners[4] = {{-.5f, -.5f, 0, 1, color, 0, 0}, {right, -.5f, 0, 1, color, u, 0},
                             {-.5f, bottom, 0, 1, color, 0, v}, {right, bottom, 0, 1, color, u, v}};
        IDirect3DDevice9_DrawPrimitiveUP(device, D3DPT_TRIANGLESTRIP, 2, corners, sizeof *corners);
        IDirect3DDevice9_EndScene(device);
    }
    if (old_target && old_target != target) IDirect3DDevice9_SetRenderTarget(device, 0, old_target);
    if (old_target) IDirect3DSurface9_Release(old_target);
    IDirect3DStateBlock9_Apply(saved);
    IDirect3DStateBlock9_Release(saved);
}

static void save(IDirect3DDevice9 *device, IDirect3DSurface9 *back, const D3DSURFACE_DESC *desc) {
    IDirect3DSurface9 *copy = NULL;
    D3DLOCKED_RECT locked;
    if (FAILED(IDirect3DDevice9_CreateOffscreenPlainSurface(device, desc->Width, desc->Height, desc->Format,
                                                           D3DPOOL_SYSTEMMEM, &copy, NULL)))
        return;
    if (SUCCEEDED(IDirect3DDevice9_GetRenderTargetData(device, back, copy)) &&
        SUCCEEDED(IDirect3DSurface9_LockRect(copy, &locked, NULL, D3DLOCK_READONLY))) {
        int green = desc->Format == D3DFMT_R5G6B5 ? 6 : desc->Format == D3DFMT_X1R5G5B5 || desc->Format == D3DFMT_A1R5G5B5 ? 5 : 8;
        overlay_save_pixels(locked.pBits, locked.Pitch, desc->Width, desc->Height, green);
        IDirect3DSurface9_UnlockRect(copy);
    }
    IDirect3DSurface9_Release(copy);
}

static void before_present(IDirect3DDevice9 *device, IDirect3DSurface9 *back) {
    D3DSURFACE_DESC desc;
    if (!back || FAILED(IDirect3DSurface9_GetDesc(back, &desc)) || !overlay_frame(desc.Width, desc.Height)) return;
    if (overlay_panel()) draw(device, back, overlay_panel());
    if (overlay_wants_screenshot()) save(device, back, &desc);
}

// The device shows its picture with its own swap chain, so one frame can go through several of these hooks.
static __thread int presenting;

static HRESULT STDMETHODCALLTYPE hook_Present(IDirect3DDevice9 *device, const RECT *from, const RECT *to, HWND window,
                                              const RGNDATA *dirty) {
    IDirect3DSurface9 *back = NULL;
    if (!presenting++ && SUCCEEDED(IDirect3DDevice9_GetBackBuffer(device, 0, 0, D3DBACKBUFFER_TYPE_MONO, &back))) {
        before_present(device, back);
        IDirect3DSurface9_Release(back);
    }
    HRESULT result = ORIGINAL(device, Present)(device, from, to, window, dirty);
    presenting--;
    return result;
}

static HRESULT STDMETHODCALLTYPE hook_ChainPresent(IDirect3DSwapChain9 *chain, const RECT *from, const RECT *to,
                                                   HWND window, const RGNDATA *dirty, DWORD flags) {
    IDirect3DSurface9 *back = NULL;
    IDirect3DDevice9 *device = NULL;
    if (!presenting++ && SUCCEEDED(IDirect3DSwapChain9_GetBackBuffer(chain, 0, D3DBACKBUFFER_TYPE_MONO, &back))) {
        if (SUCCEEDED(IDirect3DSwapChain9_GetDevice(chain, &device))) {
            before_present(device, back);
            IDirect3DDevice9_Release(device);
        }
        IDirect3DSurface9_Release(back);
    }
    HRESULT result = ORIGINAL(chain, Present)(chain, from, to, window, dirty, flags);
    presenting--;
    return result;
}

static HRESULT STDMETHODCALLTYPE hook_CreateDevice(IDirect3D9 *d3d, UINT adapter, D3DDEVTYPE type, HWND focus,
                                                   DWORD flags, D3DPRESENT_PARAMETERS *parameters,
                                                   IDirect3DDevice9 **device) {
    HRESULT result = ORIGINAL(d3d, CreateDevice)(d3d, adapter, type, focus, flags, parameters, device);
    if (SUCCEEDED(result)) {
        IDirect3DSwapChain9 *chain;
        HOOK_METHOD(*device, Present, hook_Present);
        if (SUCCEEDED(IDirect3DDevice9_GetSwapChain(*device, 0, &chain))) {
            HOOK_METHOD(chain, Present, hook_ChainPresent);
            IDirect3DSwapChain9_Release(chain);
        }
    }
    return result;
}

static IDirect3D9 *WINAPI hook_Direct3DCreate9(UINT version) {
    void *target = (void *)GetProcAddress(GetModuleHandleW(L"d3d9.dll"), "Direct3DCreate9");
    IDirect3D9 *d3d = ((IDirect3D9 * (WINAPI *)(UINT)) original_of(target))(version);
    if (d3d) HOOK_METHOD(d3d, CreateDevice, hook_CreateDevice);
    return d3d;
}

void d3d9_attach(void) {
    static BOOL done;
    if (!done) done = hook_export(L"d3d9.dll", "Direct3DCreate9", hook_Direct3DCreate9);
}
