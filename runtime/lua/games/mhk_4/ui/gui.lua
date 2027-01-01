-- The windows of the menus and the HUD belong to the library CEGUI 0.5. The game's own ones come from the files
-- *.layout in D/Mhkart4/menu, which show the types and properties that a window can have.

local ffi = require "ffi"
local symbols = require "games.mhk_4.symbols"

ffi.cdef [[
void *__stdcall GetModuleHandleA(const char *);
void *__stdcall GetProcAddress(void *, const char *);
typedef struct { double _[19]; } cegui_string;
typedef struct { float scale_x, x, scale_y, y; } cegui_position;
typedef struct { uint32_t methods; void *callback; uintptr_t object; } cegui_slot;
typedef uint8_t (__thiscall *cegui_callback)(uintptr_t, const void *);
]]

local gui = {}

local function import(name, ctype)
    local address = ffi.C.GetProcAddress(ffi.C.GetModuleHandleA("CEGUIBase.dll"), name)
    if address == nil then error("CEGUIBase.dll has no " .. name) end
    return ffi.cast(ctype, address)
end
local new_string = import("??0String@CEGUI@@QAE@PBE@Z", "void *(__thiscall *)(cegui_string *, const char *)")
local delete_string = import("??1String@CEGUI@@QAE@XZ", "void (__thiscall *)(cegui_string *)")
local text_of = import("?c_str@String@CEGUI@@QBEPBDXZ", "const char *(__thiscall *)(const void *)")
local manager = import("?ms_Singleton@?$Singleton@VWindowManager@CEGUI@@@CEGUI@@1PAVWindowManager@2@A", "void **")
local create_window = import("?createWindow@WindowManager@CEGUI@@QAEPAVWindow@2@ABVString@2@0@Z",
                             "void *(__thiscall *)(void *, const cegui_string *, const cegui_string *)")
local destroy_window = import("?destroyWindow@WindowManager@CEGUI@@QAEXPAVWindow@2@@Z",
                              "void (__thiscall *)(void *, void *)")
local add_window = import("?addChildWindow@Window@CEGUI@@QAEXPAV12@@Z", "void (__thiscall *)(void *, void *)")
local set_property = import("?setProperty@PropertySet@CEGUI@@QAEXABVString@2@0@Z",
                            "void (__thiscall *)(void *, const cegui_string *, const cegui_string *)")
local set_text = import("?setText@Window@CEGUI@@QAEXABVString@2@@Z",
                        "void (__thiscall *)(void *, const cegui_string *)")
local get_text = import("?getText@Window@CEGUI@@QBEABVString@2@XZ", "const void *(__thiscall *)(void *)")
local set_position = import("?setPosition@Window@CEGUI@@QAEXABVUVector2@2@@Z",
                            "void (__thiscall *)(void *, const cegui_position *)")
local set_visible = import("?setVisible@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_enabled = import("?setEnabled@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_modal = import("?setModalState@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_alpha = import("?setAlpha@Window@CEGUI@@QAEXM@Z", "void (__thiscall *)(void *, float)")
local to_back = import("?moveToBack@Window@CEGUI@@QAEXXZ", "void (__thiscall *)(void *)")
local scroll_position = import("?getScrollPosition@Scrollbar@CEGUI@@QBEMXZ", "float (__thiscall *)(void *)")
local is_hovering = import("?isHovering@ButtonBase@CEGUI@@QBE_NXZ", "uint8_t (__thiscall *)(void *)")
local clicked = import("?EventClicked@PushButton@CEGUI@@2VString@2@B", "void *")
local wheel_turned = import("?EventMouseWheel@Window@CEGUI@@2VString@2@B", "void *")

-- Calls a function with texts in UTF-8 as strings of CEGUI.
local first, second = ffi.new("cegui_string"), ffi.new("cegui_string")
local function with_string(f, window, text)
    new_string(first, text)
    f(window, first)
    delete_string(first)
end
local function with_strings(f, object, a, b)
    new_string(first, a)
    new_string(second, b)
    local result = f(object, first, second)
    delete_string(second)
    delete_string(first)
    return result
end

function gui.set(window, property, value) with_strings(set_property, window, property, value) end

-- The name must be a new one. The type is one of Speed.scheme.
function gui.create(parent, kind, name, properties)
    local window = with_strings(create_window, manager[0], kind, name)
    for property, value in pairs(properties) do gui.set(window, property, value) end
    add_window(parent, window)
    return window
end

function gui.destroy(window)
    set_modal(window, 0)
    destroy_window(manager[0], window)
end

function gui.set_text(window, text) with_string(set_text, window, text) end
function gui.text(window) return ffi.string(text_of(get_text(window))) end
function gui.show(window, visible) set_visible(window, visible and 1 or 0) end
function gui.enable(window, enabled) set_enabled(window, enabled and 1 or 0) end
function gui.set_alpha(window, alpha) set_alpha(window, alpha) end
function gui.move_to_back(window) to_back(window) end
function gui.is_hovered(button) return is_hovering(button) ~= 0 end
function gui.scroll_position(scrollbar) return scroll_position(scrollbar) end

local position = ffi.new("cegui_position")
-- The upper left corner in pixels of the parent
function gui.move(window, x, y)
    position.x, position.y = x, y
    set_position(window, position)
end

-- CEGUI calls a method of an object, and the object is only a number here. The event of the mouse wheel says how far it
-- was turned.
local handlers = {}
local on_event = ffi.cast("cegui_callback", function(number, event)
    local ok, message = pcall(handlers[tonumber(number)], event)
    if not ok then restomod.log("error in a handler of a window: %s", message) end
    return 1
end)
local new = restomod.func(symbols.new)
local connection = ffi.new("void *[2]") -- the object and its counter
local delete_connection = import("??1?$RefCounted@VBoundSlot@CEGUI@@@CEGUI@@QAE@XZ", "void (__thiscall *)(void **)")

local function subscribe(window, event, handler)
    handlers[#handlers + 1] = handler
    local slot = ffi.cast("cegui_slot *", new(ffi.sizeof("cegui_slot")))
    slot.methods, slot.callback, slot.object = 0x52C3FC, on_event, #handlers
    local events = ffi.cast("uint8_t *", window) + 0x10
    local method = ffi.cast("void *(__thiscall **)(void *, void **, void *, cegui_slot *)",
                            ffi.cast("void ***", events)[0])[2]
    method(events, connection, event, slot)
    delete_connection(connection)
end

function gui.on_click(window, handler) subscribe(window, clicked, function() handler() end) end

-- handler(change) runs when the mouse wheel turns over the window or over a part of it that has no use for it. Up is
-- above 0.
function gui.on_wheel(window, handler)
    subscribe(window, wheel_turned, function(event)
        handler(ffi.cast("const float *", ffi.cast("const uint8_t *", event) + 0x24)[0])
    end)
end

return gui
