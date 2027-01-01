-- Pages of mods in the menu of Moorhuhn Kart 3. Each lies over a page of the game, as a child of its window, because
-- the game shows the window of its own page again for every picture. All mods share this file, so there is one place
-- that knows when the windows are gone.

local mhk3 = require "games.mhk_3"
local gui = require "games.mhk_3.ui.gui"
local symbols = mhk3.symbols

local click_sound = restomod.func(symbols.click_sound)
local change_page = restomod.func(symbols.change_page)

local ESCAPE = 0x1B

local pages = {}
local owners = {}
local menu -- of the game, while it is there

local function run(owner, id, what, ...)
    local row = owner.row(id)
    if row and row[what] then row[what](...) end
end

-- The makers of the widgets find a row of the view by its ID, because every view has new ones.
local function add_row_functions(owner)
    function owner.row(id)
        for _, row in ipairs(owner.view and owner.view.rows or {}) do
            if row.id == id then return row end
        end
    end
    function owner.press(id) return function() run(owner, id, "press") end end
    function owner.change(id, by) return function() run(owner, id, "change", by) end end
    function owner.value(id)
        return function()
            local row = owner.row(id)
            return row and row.value
        end
    end
end

-- The page has window and key while it is open, and the inputs and updates of its widgets.
local function add_widget_functions(owner, page, back)
    -- Runs for each picture while the page is open.
    function owner.on_update(update) page.updates[#page.updates + 1] = update end

    -- A text that changes with the view
    function owner.live(parent, x, y, width, height, get, label_options)
        local shown = get() or ""
        local made = gui.label(parent, x, y, width, height, shown, label_options)
        owner.on_update(function()
            local now = get() or ""
            if now ~= shown then
                shown = now
                gui.set_text(made, now)
            end
        end)
        return made
    end

    -- A value between two arrows. The value can come from get() instead of the row.
    function owner.add_choice(parent, id, x, y, width, label_options, get)
        label_options = label_options or {}
        label_options.align = "HorzCentred"
        gui.arrow(parent, x, y - 5, "Left", owner.change(id, -1))
        gui.arrow(parent, x + width - 54, y - 5, "Right", owner.change(id, 1))
        owner.live(parent, x + 54, y, width - 108, 44, get or owner.value(id), label_options)
    end

    -- The player types into a box of the game, and the row can answer with another text, such as capital letters.
    function owner.add_input(parent, id, x, y, width, length)
        local text = owner.value(id)() or ""
        local made = gui.window(parent, "Editbox", x, y + 2, width, 40,
                                {Font = "VerdanaMediumItalic", MaxTextLength = tostring(length)})
        gui.set_text(made, text)
        page.inputs[#page.inputs + 1] = {id = id, window = made, text = text}
        return made
    end

    function owner.add_back(parent)
        gui.picture_button(parent, 16, 622, 135, 130, "ChipRacer image:BackButton", "ChipRacer image:BackButtonHover",
                           back)
        gui.label(parent, 156, 684, 300, 32, owner.view.back)
    end
end

local function read_inputs(owner, page)
    for _, input in ipairs(page.inputs) do
        local typed = gui.text(input.window)
        if typed ~= input.text then
            input.text = typed
            run(owner, input.id, "set", typed)
        end
    end
end
local function write_inputs(owner, page)
    for _, input in ipairs(page.inputs) do
        local value = owner.value(input.id)() or ""
        if value ~= input.text then
            input.text = value
            gui.set_text(input.window, value)
        end
    end
end

local function forget(page) page.window, page.key, page.inputs, page.updates = nil, nil, {}, {} end
local function close(page)
    if page.window then gui.destroy(page.window) end
    forget(page)
end

-- The pages of one mod. The options are:
--
--   game_page(menu)       the page of the game that they lie over
--   opens_game_page       true if this page of the game has to open first, when the menu shows another one
--   add_button(window)    puts the button of the mod into the window of that page
--   background            a picture like "LanOption image:Background"
--   layouts               name of a view -> maker(window), which makes the widgets
--   key(view)             a text that changes when the page needs other widgets
--   back()                for Escape and the button for going back
--
-- The result has view, the last view, and show(view), which has to run for each picture of the menu. show(nil) closes
-- the page. menu() gives the menu of the game. The other functions are for the makers.
function pages.new(options)
    local owner, page = {}, {inputs = {}, updates = {}}
    local game_page -- known once the button is there
    add_row_functions(owner)
    add_widget_functions(owner, page, options.back)

    function owner.menu() return menu end

    function owner.show(view)
        owner.view = view
        if not view or not game_page then return close(page) end
        if options.opens_game_page and menu.page ~= game_page then change_page(menu, game_page) end
        local wanted = view.name .. "\n" .. options.key(view)
        if wanted ~= page.key then
            close(page)
            page.key = wanted
            page.window = gui.picture(game_page.window, 0, 0, gui.WIDTH, gui.HEIGHT, options.background,
                                      {AlwaysOnTop = "True"})
            options.layouts[view.name](page.window)
        end
        for _, update in ipairs(page.updates) do update() end
        write_inputs(owner, page)
    end

    owners[#owners + 1] = {
        is_open = function() return page.window ~= nil end,
        back = options.back,
        frame = function()
            if not game_page then
                game_page = options.game_page(menu)
                options.add_button(game_page.window)
            end
            read_inputs(owner, page)
        end,
        forget = function()
            game_page, owner.view = nil, nil
            forget(page)
        end,
    }
    return owner
end

restomod.hook(symbols.run_menu, function(original, this)
    menu = this
    for _, owner in ipairs(owners) do owner.frame() end
    for _, action in ipairs(gui.take_clicks()) do
        click_sound(menu)
        action()
    end
    return original(this)
end)

-- The game deletes the menu before it loads a race.
restomod.hook(symbols.load_race, function(original, ...)
    menu = nil
    gui.forget_clicks()
    for _, owner in ipairs(owners) do owner.forget() end
    return original(...)
end)

restomod.on_key(ESCAPE, function()
    for _, owner in ipairs(owners) do
        if owner.is_open() then owner.back() end
    end
end)

return pages
