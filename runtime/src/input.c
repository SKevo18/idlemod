#define DIRECTINPUT_VERSION 0x0800
#define COBJMACROS
#define CINTERFACE
#include <initguid.h>
#include <dinput.h>

#include "hooks.h"
#include "lauxlib.h"
#include "overlay.h"
#include "runtime.h"

// While a script has the keyboard, the game gets no key messages, and every way to ask for the state of a key says that
// it is up. The mouse stays with the game. The script itself gets its keys from GetAsyncKeyState, which does not depend
// on how and on which thread the game reads its input.
// After that the game still sees nothing until all keys are up. Otherwise the Escape that closes the console would also
// open the menu of the game.
static volatile BOOL capturing, releasing;
static BOOL watched[256];

int l_capture(lua_State *L) {
    BOOL next = lua_toboolean(L, 1);
    releasing = !next && (capturing || releasing);
    capturing = next;
    return 0;
}

int l_watch(lua_State *L) {
    int key = luaL_checkint(L, 1);
    luaL_argcheck(L, key > 0 && key < 256, 1, "not a virtual key");
    watched[key] = TRUE;
    return 0;
}

static BOOL is_blocked(void) { return capturing || releasing; }

// The key left of the 1 has scan code 29h. On a Mac with an ISO keyboard it is 56h, the key next to the left Shift on
// other keyboards.
static const int console_scans[2] = {0x29, 0x56};

static BOOL is_console_message(LPARAM data) {
    int scan = data >> 16 & 0x1FF;
    return scan == console_scans[0] || scan == console_scans[1];
}

// Takes key messages away from the game. A key that goes up always passes, because it can be one that was down before
// the console opened. Keys with Alt have other messages, so Alt+F4 still works.
static LRESULT CALLBACK on_message(int code, WPARAM removed, LPARAM data) {
    MSG *message = (MSG *)data;
    if (code == HC_ACTION) {
        BOOL key = message->message >= WM_KEYFIRST && message->message <= WM_DEADCHAR;
        BOOL up = message->message == WM_KEYUP;
        if (key && (is_console_message(message->lParam) || (is_blocked() && !up)))
            *message = (MSG){message->hwnd, WM_NULL, 0, 0, message->time, message->pt};
    }
    return CallNextHookEx(NULL, code, removed, data);
}

// Finds out if the game has the keyboard, and hooks the thread of its window. That is not always the main thread.
static BOOL has_keyboard(void) {
    static DWORD threads[4];
    DWORD process, thread = GetWindowThreadProcessId(GetForegroundWindow(), &process);
    if (!thread || process != GetCurrentProcessId()) return FALSE;
    for (int i = 0; i < 4 && threads[i] != thread; i++) {
        if (threads[i]) continue;
        threads[i] = thread;
        if (!SetWindowsHookExW(WH_GETMESSAGE, on_message, NULL, thread))
            log_line("cannot listen to the keyboard messages (error %lu)", GetLastError());
        break;
    }
    return TRUE;
}

static BOOL is_mouse_button(int key) { return key == VK_LBUTTON || key == VK_RBUTTON || (key >= VK_MBUTTON && key <= VK_XBUTTON2); }

static SHORT real_key_state(int key) {
    return ((__typeof__(&GetAsyncKeyState))original_of(GetAsyncKeyState))(key);
}

static void send_text(int key) {
    BYTE states[256] = {0};
    wchar_t text[5] = {0};
    char utf8[16];
    static const int modifiers[] = {VK_SHIFT, VK_CONTROL, VK_MENU};
    for (int i = 0; i < 3; i++) states[modifiers[i]] = real_key_state(modifiers[i]) & 0x8000 ? 0x80 : 0;
    states[VK_CAPITAL] = ((__typeof__(&GetKeyState))original_of(GetKeyState))(VK_CAPITAL) & 1;
    states[key] = 0x80;
    // 4 keeps accents that are waiting for their letter out of the game.
    if (ToUnicode(key, MapVirtualKeyW(key, MAPVK_VK_TO_VSC), states, text, 4, 4) < 1 || text[0] < L' ') return;
    to_utf8(text, utf8, sizeof utf8);
    overlay_event("char", 0, utf8);
}

void input_frame(void) {
    enum { REPEAT_DELAY = 400, REPEAT_RATE = 40 }; // milliseconds
    static BOOL down[256], was_capturing;
    static DWORD next_repeat;
    if (!has_keyboard()) {
        releasing = FALSE;
        return;
    }

    int console[2] = {MapVirtualKeyW(console_scans[0], MAPVK_VSC_TO_VK), MapVirtualKeyW(console_scans[1], MAPVK_VSC_TO_VK)};
    BOOL started = capturing && !was_capturing;
    BOOL any_down = FALSE;
    was_capturing = capturing;
    for (int key = VK_BACK; key < 255; key++) {
        BOOL is_console = key == console[0] || key == console[1];
        if (is_mouse_button(key) || (!is_console && !was_capturing && !releasing && !watched[key])) continue;
        SHORT state = real_key_state(key);
        any_down = any_down || (state & 0x8000);
        // The lowest bit is set for a key that was pressed and released since the last frame.
        BOOL pressed = !down[key] && (state & 0x8001);
        BOOL held = down[key] && (state & 0x8000);
        down[key] = (state & 0x8000) != 0;
        if (started && !is_console) continue; // these were pressed before the console opened
        if (!is_console && !was_capturing && !watched[key]) continue;

        DWORD now = GetTickCount();
        if (pressed) next_repeat = now + REPEAT_DELAY;
        else if (held && !is_console && !watched[key] && (LONG)(now - next_repeat) >= 0) next_repeat = now + REPEAT_RATE;
        else continue;
        overlay_event("key", is_console ? VK_OEM_3 : key, NULL);
        if (!is_console && was_capturing && capturing) send_text(key);
    }
    if (!any_down) releasing = FALSE;
}

static SHORT WINAPI hook_GetAsyncKeyState(int key) {
    SHORT state = ((__typeof__(&GetAsyncKeyState))original_of(GetAsyncKeyState))(key);
    return is_blocked() && !is_mouse_button(key) ? 0 : state;
}

static SHORT WINAPI hook_GetKeyState(int key) {
    SHORT state = ((__typeof__(&GetKeyState))original_of(GetKeyState))(key);
    return is_blocked() && !is_mouse_button(key) ? 0 : state;
}

static BOOL WINAPI hook_GetKeyboardState(PBYTE states) {
    BOOL ok = ((__typeof__(&GetKeyboardState))original_of(GetKeyboardState))(states);
    if (ok && is_blocked())
        for (int key = 0; key < 256; key++)
            if (!is_mouse_button(key)) states[key] = 0;
    return ok;
}

static BOOL is_keyboard(IDirectInputDevice8W *device) {
    DIDEVCAPS caps = {.dwSize = sizeof(DIDEVCAPS_DX3)};
    if (FAILED(IDirectInputDevice8_GetCapabilities(device, &caps))) return FALSE;
    return (caps.dwDevType & 0xFF) == DI8DEVTYPE_KEYBOARD || (caps.dwDevType & 0xFF) == 3; // 3 before version 8
}

static HRESULT STDMETHODCALLTYPE hook_GetDeviceState(IDirectInputDevice8W *device, DWORD size, void *state) {
    HRESULT result = ORIGINAL(device, GetDeviceState)(device, size, state);
    if (SUCCEEDED(result) && is_blocked() && is_keyboard(device)) memset(state, 0, size);
    return result;
}

static HRESULT STDMETHODCALLTYPE hook_GetDeviceData(IDirectInputDevice8W *device, DWORD size, DIDEVICEOBJECTDATA *data,
                                                    DWORD *count, DWORD flags) {
    HRESULT result = ORIGINAL(device, GetDeviceData)(device, size, data, count, flags);
    if (SUCCEEDED(result) && is_blocked() && count && is_keyboard(device)) *count = 0;
    return result;
}

// A game that has the keyboard for itself gets no key messages, and then the console key would do nothing.
static HRESULT STDMETHODCALLTYPE hook_SetCooperativeLevel(IDirectInputDevice8W *device, HWND window, DWORD flags) {
    if (flags & DISCL_EXCLUSIVE && is_keyboard(device)) flags = (flags & ~DISCL_EXCLUSIVE) | DISCL_NONEXCLUSIVE;
    return ORIGINAL(device, SetCooperativeLevel)(device, window, flags);
}

static void hook_device(IDirectInputDevice8W *device) {
    HOOK_METHOD(device, GetDeviceState, hook_GetDeviceState);
    HOOK_METHOD(device, GetDeviceData, hook_GetDeviceData);
    HOOK_METHOD(device, SetCooperativeLevel, hook_SetCooperativeLevel);
}

// Every version of a device has these methods at the same place. A device of our own has the same ones as the game's.
static void look_into(const wchar_t *dll, const char *function, DWORD version, const IID *const *interfaces, int count) {
    HMODULE module = GetModuleHandleW(dll);
    HRESULT(WINAPI * create)(HINSTANCE, DWORD, REFIID, void **, IUnknown *) =
        (__typeof__(create))(void *)GetProcAddress(module, function);
    for (int i = 0; create && i < count; i++) {
        IDirectInput8W *input;
        IDirectInputDevice8W *device;
        if (FAILED(create(GetModuleHandleW(NULL), version, interfaces[i], (void **)&input, NULL))) continue;
        if (SUCCEEDED(IDirectInput8_CreateDevice(input, &GUID_SysKeyboard, &device, NULL))) {
            hook_device(device);
            IDirectInputDevice8_Release(device);
        }
        IDirectInput8_Release(input);
    }
}

void input_attach(void) {
    static const IID *const version8[] = {&IID_IDirectInput8A, &IID_IDirectInput8W};
    static const IID *const older[] = {&IID_IDirectInputA, &IID_IDirectInputW, &IID_IDirectInput2A, &IID_IDirectInput2W,
                                       &IID_IDirectInput7A, &IID_IDirectInput7W};
    static BOOL user32, dinput8, dinput;
    if (!user32) {
        user32 = TRUE;
        hook_function(GetAsyncKeyState, hook_GetAsyncKeyState);
        hook_function(GetKeyState, hook_GetKeyState);
        hook_function(GetKeyboardState, hook_GetKeyboardState);
    }
    if (!dinput8 && GetModuleHandleW(L"dinput8.dll")) {
        dinput8 = TRUE;
        look_into(L"dinput8.dll", "DirectInput8Create", 0x0800, version8, 2);
    }
    if (!dinput && GetModuleHandleW(L"dinput.dll")) {
        dinput = TRUE;
        look_into(L"dinput.dll", "DirectInputCreateEx", 0x0700, older, 6);
    }
}
