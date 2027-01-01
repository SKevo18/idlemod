-- The widgets of Moorhuhn Kart 3 for mods. The game uses CEGUI for its menus and for the texts over a race, and this
-- makes windows of the same types with the same pictures and fonts. All places are for 1024x768.

local ffi = require "ffi"
local values = require "lib.values"
local mhk3 = require "games.mhk_3"
local symbols = mhk3.symbols

local new = restomod.func(symbols.new)

ffi.cdef [[
void *__stdcall GetModuleHandleA(const char *);
void *__stdcall GetProcAddress(void *, const char *);
]]
local library = ffi.C.GetModuleHandleA("CEGUIBase.dll")
local function import(ctype, name)
    local address = ffi.C.GetProcAddress(library, name)
    if address == nil then error("CEGUI has no " .. name) end
    return ffi.cast(ctype, address)
end

local make_string = import("void *(__thiscall *)(void *, const char *)", "??0String@CEGUI@@QAE@PBE@Z")
local free_string = import("void (__thiscall *)(void *)", "??1String@CEGUI@@QAE@XZ")
local text_of = import("const char *(__thiscall *)(const void *)", "?c_str@String@CEGUI@@QBEPBDXZ")
local windows = import("void *(*)(void)", "?getSingletonPtr@WindowManager@CEGUI@@SAPAV12@XZ")
local create = import("void *(__thiscall *)(void *, const void *, const void *)",
                      "?createWindow@WindowManager@CEGUI@@QAEPAVWindow@2@ABVString@2@0@Z")
local destroy = import("void (__thiscall *)(void *, void *)", "?destroyWindow@WindowManager@CEGUI@@QAEXPAVWindow@2@@Z")
local add_child = import("void (__thiscall *)(void *, void *)", "?addChildWindow@Window@CEGUI@@QAEXPAV12@@Z")
local set_property = import("void (__thiscall *)(void *, const void *, const void *)",
                            "?setProperty@PropertySet@CEGUI@@QAEXABVString@2@0@Z")
local set_text = import("void (__thiscall *)(void *, const void *)", "?setText@Window@CEGUI@@QAEXABVString@2@@Z")
local get_text = import("const void *(__thiscall *)(const void *)", "?getText@Window@CEGUI@@QBEABVString@2@XZ")
local set_place = import("void (__thiscall *)(void *, const float *)",
                         "?setWindowPosition@Window@CEGUI@@QAEXABVUVector2@2@@Z")
local set_size = import("void (__thiscall *)(void *, const float *)",
                        "?setWindowSize@Window@CEGUI@@QAEXABVUVector2@2@@Z")
local release = import("void (__thiscall *)(void *)", "?release@Referenced@CEGUI@@QBEXXZ")

local gui = {
    WIDTH = 1024, HEIGHT = 768,
    BLACK = "FF000000", WHITE = "FFFFFFFF", RED = "FFC00000",
    clicked = import("const void *", "?EventClicked@PushButton@CEGUI@@2VString@2@B"),
    accepted = import("const void *", "?EventTextAccepted@Editbox@CEGUI@@2VString@2@B"),
    -- window; window, on
    move_to_back = import("void (__thiscall *)(void *)", "?moveToBack@Window@CEGUI@@QAEXXZ"),
    set_visible = import("void (__thiscall *)(void *, bool)", "?setVisible@Window@CEGUI@@QAEX_N@Z"),
    set_enabled = import("void (__thiscall *)(void *, bool)", "?setEnabled@Window@CEGUI@@QAEX_N@Z"),
}

local STRING_SIZE = 152

-- Call a function with texts as strings of CEGUI.
local first, second = ffi.new("uint8_t[?]", STRING_SIZE), ffi.new("uint8_t[?]", STRING_SIZE)
local function with_string(call, this, text)
    make_string(first, text)
    call(this, first)
    free_string(first)
end
local function with_strings(call, this, a, b)
    make_string(first, a)
    make_string(second, b)
    local result = call(this, first, second)
    free_string(first)
    free_string(second)
    return result
end

function gui.set(window, name, value) with_strings(set_property, window, name, value) end
function gui.set_text(window, text) with_string(set_text, window, text) end
function gui.text(window) return ffi.string(text_of(get_text(window))) end
function gui.destroy(window) destroy(windows(), window) end

local pair = ffi.new("float[4]")
local function relative(x, y)
    pair[0], pair[1], pair[2], pair[3] = x / gui.WIDTH, 0, y / gui.HEIGHT, 0
    return pair
end
function gui.move(window, x, y) set_place(window, relative(x, y)) end

function gui.window(parent, kind, x, y, width, height, properties)
    local made = with_strings(create, windows(), "ChipRacer/" .. kind, "")
    set_size(made, relative(width, height))
    gui.move(made, x, y)
    for name, value in pairs(properties or {}) do gui.set(made, name, value) end
    add_child(parent, made)
    return made
end

-- The options are color, font ("Small", "Medium", "Large" or "LargeItalic") and align.
function gui.label(parent, x, y, width, height, text, options)
    options = options or {}
    local color = options.color or gui.BLACK
    local made = gui.window(parent, "StaticText", x, y, width, height, {
        Font = "Verdana" .. (options.font or "Medium"), HorzFormatting = options.align or "LeftAligned",
        VertFormatting = "VertCentred", TextColours = ("tl:%s tr:%s bl:%s br:%s"):format(color, color, color, color),
        FrameEnabled = "False", BackgroundEnabled = "False",
    })
    gui.set_text(made, text)
    return made
end

-- What happens after a click. It waits for the next picture, because CEGUI must not lose a window inside of its event.
local actions, waiting = {}, {}
local on_event = ffi.cast("bool (__thiscall *)(void *, const void *)", function(number)
    waiting[#waiting + 1] = actions[values.address(number)]
    return true
end)

-- CEGUI keeps and deletes this object, so it comes from the memory of the game and has a type of the game.
ffi.cdef [[
typedef struct { void **methods; int32_t _4; void *call; int32_t _C; uintptr_t number; int32_t _14; } mhk3_subscriber;
]]
local connection = ffi.new("void *[1]")
local subscribe = ffi.typeof("void *(__thiscall *)(void *, void **, const void *, mhk3_subscriber *)")

-- The event is gui.clicked or gui.accepted.
function gui.on(window, event, action)
    gui.set(window, "WantsMultiClickEvents", "False") -- else the second of two fast clicks is not a click
    actions[#actions + 1] = action
    local subscriber = ffi.cast("mhk3_subscriber *", new(ffi.sizeof("mhk3_subscriber")))
    ffi.fill(subscriber, ffi.sizeof("mhk3_subscriber"))
    subscriber.methods, subscriber.call = ffi.cast("void **", symbols.subscriber_methods), ffi.cast("void *", on_event)
    subscriber.number = #actions
    local events = ffi.cast("uint8_t *", window) + 0x10
    ffi.cast(subscribe, ffi.cast("void ***", events)[0][2])(events, connection, event, subscriber)
    if connection[0] ~= nil then release(connection[0]) end
end

-- What was clicked since the last call, as a list of actions.
function gui.take_clicks()
    local todo = waiting
    waiting = {}
    return todo
end

-- The game deletes all windows when it leaves the menu.
function gui.forget_clicks() actions, waiting = {}, {} end

function gui.button(parent, x, y, width, height, text, action, font)
    local made = gui.window(parent, "Button", x, y, width, height, {Font = "Verdana" .. (font or "Medium")})
    gui.set_text(made, text)
    gui.on(made, gui.clicked, action)
    return made
end

-- The pictures are like "ChipRacer image:BackButton".
function gui.picture_button(parent, x, y, width, height, normal, hover, action)
    local made = gui.window(parent, "ImageButton", x, y, width, height, {
        NormalImage = "set:" .. normal, DisabledImage = "set:" .. normal,
        HoverImage = "set:" .. hover, PushedImage = "set:" .. hover,
    })
    gui.on(made, gui.clicked, action)
    return made
end

-- The direction is "Left" or "Right".
function gui.arrow(parent, x, y, direction, action)
    local picture = ("ChipRacer image:%sButton"):format(direction)
    return gui.picture_button(parent, x, y, 54, 54, picture, picture .. "Hover", action)
end

function gui.picture(parent, x, y, width, height, picture, properties)
    local all = {Image = "set:" .. picture, FrameEnabled = "False", BackgroundEnabled = "False"}
    for name, value in pairs(properties or {}) do all[name] = value end
    return gui.window(parent, "StaticImage", x, y, width, height, all)
end

return gui
