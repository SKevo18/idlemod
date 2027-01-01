-- The console that scripts fill with cheats. It opens with the key left of the 1, like in the games of Valve.
--
-- Every entry is a line of the menu and also a command, so "speed 2" does the same as choosing it with the arrow keys.

local core = require "restomod.core"
local overlay = require "restomod.overlay"
local undo = require "restomod.undo"
local text = require "lib.text"
local values = require "lib.values"

local menu = {KEY = 0xC0} -- the virtual key code of the key that opens it
local entries, output = {}, {}
local open, input, chosen, dirty = false, "", 1, true
local seen_width, seen_rows
local last_use = 0 -- when something was used that has no state, such as an action

local KEY = {back = 0x08, tab = 0x09, enter = 0x0D, escape = 0x1B, page_up = 0x21, page_down = 0x22,
             left = 0x25, up = 0x26, right = 0x27, down = 0x28}
local COLOR = {text = 0xECE9DC, muted = 0xA9AE9B, on = 0x7FD08A, accent = 0xFF8A5C, chosen = 0x3A5F43}

function menu.print(format, ...)
    local printed = select("#", ...) > 0 and format:format(...) or tostring(format)
    for line in (printed .. "\n"):gmatch("(.-)\n") do output[#output + 1] = line end
    while #output > 50 do table.remove(output, 1) end
    dirty = true
end

-- Runs a handler of a script. An error shows up in the console and leaves the game alone.
local function run(entry, ...)
    if not entry.handler then return true end
    local ok, message = pcall(entry.handler, ...)
    if not ok then
        menu.print("%s: %s", entry.name, message)
        core.log(("error in the menu, %s: %s"):format(entry.name, message))
    end
    return ok
end

local function add(entry)
    if entry.name:find("%s") or menu.find(entry.name) then
        error(("the menu cannot have an entry %q"):format(entry.name), 3)
    end
    entries[#entries + 1] = entry
    undo.add(function()
        for i, e in ipairs(entries) do
            if e == entry then return table.remove(entries, i) end
        end
    end)
    overlay.start()
    return entry
end

-- A switch. handler(on) can be left out, because entry.on always has the state.
function menu.toggle(name, description, handler)
    local entry = {name = name, description = description, handler = handler, on = false}
    function entry.set(on)
        if on == entry.on then return end
        entry.on = on
        if not run(entry, on) then entry.on = not on end
    end
    function entry.command(word)
        local states = {["1"] = true, on = true, ["0"] = false, off = false}
        if word and states[word] == nil then return menu.print("%s is on or off", name) end
        if word then entry.set(states[word]) else entry.set(not entry.on) end
        menu.print("%s is %s", name, entry.on and "on" or "off")
    end
    function entry.change(by) entry.set(by > 0) end
    function entry.is_changed() return entry.on end
    function entry.show() return entry.on and "on" or "off", entry.on and COLOR.on end
    return add(entry)
end

-- A number between range.min and range.max that changes in steps. handler(value) runs after each change.
function menu.number(name, description, range, handler)
    local entry = {name = name, description = description, handler = handler, value = range.value or range.min}
    local first = entry.value
    function entry.set(value)
        value = values.clamp(value, range.min, range.max)
        local old = entry.value
        entry.value = value
        if not run(entry, value) then entry.value = old end
    end
    function entry.command(word)
        if word and not tonumber(word) then return menu.print("%s is a number from %g to %g", name, range.min, range.max) end
        entry.set(tonumber(word) or first)
        menu.print("%s is %g", name, entry.value)
    end
    function entry.change(by) entry.set(entry.value + by * (range.step or 1)) end
    function entry.is_changed() return entry.value ~= first end
    function entry.show() return ("< %g >"):format(entry.value), entry.value ~= first and COLOR.on end
    return add(entry)
end

-- The position of a name that the user typed, which can be only its beginning or its number.
local function position_of(entry, names, word)
    for i, name in ipairs(names) do
        if name:lower():sub(1, #word) == word:lower() then return i end
    end
    if names[tonumber(word)] then return tonumber(word) end
    menu.print("%s is one of: %s", entry.name, table.concat(names, ", "))
end

-- A switch with several states. The first one is the normal state. handler(state) runs after each change, and
-- entry.state always has the state.
function menu.mode(name, description, states, handler)
    local entry = {name = name, description = description, handler = handler, state = states[1]}
    local position = 1
    function entry.set(new)
        if new == position then return end
        local old = position
        position, entry.state = new, states[new]
        if not run(entry, entry.state) then position, entry.state = old, states[old] end
    end
    function entry.command(word)
        local new = position % #states + 1
        if word then new = position_of(entry, states, word) end
        if not new then return end
        entry.set(new)
        menu.print("%s is %s", name, entry.state)
    end
    function entry.change(by) entry.set((position - 1 + by) % #states + 1) end
    function entry.is_changed() return position > 1 end
    function entry.show() return ("< %s >"):format(entry.state), position > 1 and COLOR.on end
    return add(entry)
end

-- One of several names. handler(name, position) runs when the user presses Enter.
function menu.choice(name, description, names, handler)
    local entry = {name = name, description = description, handler = handler, position = 1}
    function entry.command(word)
        if word then
            local found = position_of(entry, names, word)
            if not found then return end
            entry.position = found
        end
        last_use = core.time()
        if run(entry, names[entry.position], entry.position) then menu.print("%s %s", name, names[entry.position]) end
    end
    function entry.change(by) entry.position = (entry.position - 1 + by) % #names + 1 end
    function entry.show() return ("< %s >"):format(names[entry.position]) end
    return add(entry)
end

-- A text that the user types. handler(value) runs after each change.
function menu.text(name, description, value, handler)
    local entry = {name = name, description = description, handler = handler, value = value}
    function entry.command(word)
        if word then
            local old = entry.value
            entry.value = word
            if not run(entry, word) then entry.value = old end
        end
        menu.print("%s is %s", name, entry.value)
    end
    function entry.change() end
    function entry.show() return entry.value end
    return add(entry)
end

-- Something that happens once.
function menu.action(name, description, handler)
    local entry = {name = name, description = description, handler = handler}
    function entry.command()
        last_use = core.time()
        if run(entry) then menu.print(name) end
    end
    function entry.change() end
    function entry.show() return "" end
    return add(entry)
end

-- Whether a switch, a number or a mode is not in its normal state now, or something else was used since a time.
function menu.has_effect(since)
    if last_use >= since then return true end
    for _, entry in ipairs(entries) do
        if entry.is_changed and entry.is_changed() then return true end
    end
    return false
end

function menu.find(name)
    for _, entry in ipairs(entries) do
        if entry.name == name then return entry end
    end
end

local function matches()
    local word = input:match("^%s*(%S*)")
    if word == "" then return entries end
    local list = {}
    for _, entry in ipairs(entries) do
        if entry.name:find(word, 1, true) then list[#list + 1] = entry end
    end
    return list
end

-- Runs a line as if the user had typed it.
function menu.run(line)
    local name, argument = line:match("^%s*(%S+)%s*(.-)%s*$")
    if not name then return end
    local entry = menu.find(name)
    if entry then
        entry.command(argument ~= "" and argument or nil)
    elseif name == "help" then
        menu.print("Up and Down choose, Left and Right change, Enter uses, Tab completes. You can also type a command:")
        menu.print("a name from the menu, with a value if it has one, or: help, clear, lua <code>")
    elseif name == "clear" then
        output = {}
    elseif name == "lua" then
        last_use = core.time()
        local code, message = loadstring("return " .. argument)
        if not code then code, message = loadstring(argument) end
        local results = code and {pcall(code)} or {false, message}
        for i = 2, math.max(2, #results) do menu.print("%s", tostring(results[i])) end
    else
        menu.print("there is no command %s, help shows what there is", name)
    end
    dirty = true
end

local function press(key)
    local list = matches()
    if key == menu.KEY or (key == KEY.escape and input == "") then
        open = false
    elseif key == KEY.escape then
        input = ""
    elseif key == KEY.back then
        input = text.without_last_letter(input)
    elseif key == KEY.enter then
        if input:find("%S") then
            menu.print("] %s", input)
            menu.run(input)
            input = ""
        elseif list[chosen] then
            list[chosen].command()
        end
    elseif key == KEY.tab then
        if list[chosen] then input = list[chosen].name .. " " end
    elseif key == KEY.up then
        chosen = (chosen - 2) % math.max(1, #list) + 1
    elseif key == KEY.down then
        chosen = chosen % math.max(1, #list) + 1
    elseif key == KEY.page_up then
        chosen = 1
    elseif key == KEY.page_down then
        chosen = math.max(1, #list)
    elseif (key == KEY.left or key == KEY.right) and list[chosen] then
        list[chosen].change(key == KEY.right and 1 or -1)
    end
end

function menu.event(kind, value)
    if kind == "key" and not open then
        open = value == menu.KEY
    elseif kind == "key" then
        press(value)
    elseif open then
        input, chosen = input .. value, 1
    end
    dirty = true
end

function menu.is_open() return open end

-- Uses every entry in every way and logs what fails, see test/check.c.
overlay.listen("check", function()
    for _, entry in ipairs(entries) do
        core.log("checking " .. entry.name)
        local before = #output
        for _, use in ipairs {function() entry.command() end, function() entry.change(1) end, function() entry.change(-1) end,
                              function() entry.command() end} do
            local ok, message = pcall(use)
            if not ok then core.log(("error in the menu, %s: %s"):format(entry.name, message)) end
        end
        core.log(("menu: %s = %s, %s"):format(entry.name, (entry.show()), entry.description))
        if #output == before then core.log("error: " .. entry.name .. " said nothing") end
    end
end)

local function draw(width, rows)
    local list, lines = matches(), {}
    chosen = values.clamp(chosen, 1, #list)
    local hint = "arrows and Enter, or type a command"
    lines[1] = {text.fit(restomod.game.name, width - #hint) .. hint, COLOR.accent}

    local room = math.max(3, math.floor(rows * 0.7) - 6)
    local first = values.clamp(chosen - math.floor(room / 2), 1, #list - room + 1)
    local name_width, value_width = 0, 0
    for _, entry in ipairs(entries) do
        name_width = math.max(name_width, #entry.name)
        value_width = math.max(value_width, #entry.show())
    end
    for i = first, math.min(#list, first + room - 1) do
        local value, color = list[i].show()
        local line = " " .. text.fit(list[i].name, name_width + 2) .. text.fit(value, value_width + 2) .. list[i].description
        lines[#lines + 1] = {text.fit(line, width), color or COLOR.text, i == chosen and COLOR.chosen or nil}
    end
    if #list > room then lines[#lines + 1] = {(" %d of %d"):format(chosen, #list), COLOR.muted} end

    for i = math.max(1, #output - 3), #output do lines[#lines + 1] = {text.fit(output[i], width), COLOR.muted} end
    lines[#lines + 1] = {"] " .. input .. "_", COLOR.text}
    core.panel(lines)
end

local function show()
    local _, _, width, rows = core.screen()
    if width ~= seen_width or rows ~= seen_rows then seen_width, seen_rows, dirty = width, rows, true end
    if not dirty or width == 0 then return end
    dirty = false
    if open then draw(width, rows) else core.panel() end
end
overlay.listen("frame", show)

return menu
