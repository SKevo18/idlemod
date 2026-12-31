-- Pages of mods in the menu of Moorhuhn Kart Thunder, made of the windows of the game: its buttons, frames, fonts and
-- pictures, in places like those of its own pages Lobby.layout and SingleRace.layout. All mods share it, because only one
-- page can be there at a time and only one script may answer Escape.

local mhk4 = require "games.mhk_4"
local gui, symbols = mhk4.gui, mhk4.symbols

local pages = {
    TRACK_IMAGES = {"Berlin", "Sydney", "Macao", "StPetersburg", "MexicoCity", "Peking", "USA", "LasVegas", "Dubai"},
    DRIVER_IMAGES = {"Moorhuhn", "Alien", "Pumpkin", "Affe", "Hank", "Kroet", "Frog"},
    NOTHING = "set:Speed image:FullTransparentBrush",
    YELLOW = "FFFFEC18", WHITE = "FFFFFFFF",
}
local YELLOW, WHITE = pages.YELLOW, pages.WHITE

function pages.colours(colour) return ("tl:%s tr:%s bl:%s br:%s"):format(colour, colour, colour, colour) end

-- An area is {left, top, right, bottom} as parts of the parent, or a text as in the layout files.
function pages.rect(area)
    return type(area) == "string" and area or ("{{%.6f,0},{%.6f,0},{%.6f,0},{%.6f,0}}"):format(unpack(area))
end

-- Makes windows below a parent. All names start with the one of the page.
function pages.builder(page)
    local build, count = {}, 0
    local function create(parent, kind, area, properties)
        count = count + 1
        properties.UnifiedAreaRect, properties.UnifiedMaxSize = pages.rect(area), "{{1,0},{1,0}}"
        return gui.create(parent, kind, ("%s/%d"):format(page, count), properties)
    end
    function build.label(parent, area, size, align, colour)
        return create(parent, "Speed/StaticText", area, {Font = "Comic-" .. size, HorzFormatting = align or "LeftAligned",
                                                         TextColours = pages.colours(colour or WHITE)})
    end
    function build.image(parent, area, has_frame, has_background)
        return create(parent, "Speed/StaticImage", area, {FrameEnabled = has_frame and "True" or "False",
                                                          BackgroundEnabled = has_background and "True" or "False"})
    end
    function build.edit(parent, area, length)
        return create(parent, "Speed/Editbox", area, {Font = "Comic-26", MaxTextLength = tostring(length)})
    end
    function build.button(parent, area, handler, size)
        local button = create(parent, "Speed/TextButton", area, {Font = "Comic-" .. (size or 26)})
        gui.on_click(button, handler)
        return button
    end
    function build.picture_button(parent, area, image, handler)
        local button = create(parent, "Speed/ImageButton", area, {
            NormalImage = image, HoverImage = image, PushedImage = image, DisabledImage = image,
            ZOrderChangeEnabled = "False", -- otherwise a click brings it in front of what is on it
        })
        gui.on_click(button, handler)
        return button
    end
    function build.arrow(parent, area, direction, handler)
        local icon = "set:Speed image:IconArrow" .. direction
        local button = create(parent, "Speed/IconButton", area, {IconNormal = icon .. "Normal", IconPushed = icon .. "Pushed"})
        gui.on_click(button, handler)
        return button
    end
    function build.round_button(parent, area, icon, handler)
        icon = "set:Speed image:RoundButtonGold" .. icon
        local button = create(parent, "Speed/RoundButton", area, {
            IconNormal = icon .. "Normal", IconHover = icon .. "Hover", IconPushed = icon .. "Pushed",
            IconPushedOff = icon .. "Pushed", IconDisabled = icon .. "Disabled",
        })
        gui.on_click(button, handler)
        return button
    end
    function build.scrollbar(parent, area) return create(parent, "Speed/VerticalScrollbar", area, {}) end
    return build
end

local all_owners = {}
local shown -- the page that is there now

function pages.fade_out(menu, window) menu.fade_out_start, menu.fade_out = menu.time, window end

local function fade_in(menu, window)
    gui.set_alpha(window, 0)
    gui.show(window, true)
    menu.fade_in_start, menu.fade_in = menu.time, window
end

-- The pages of one mod. The options are:
--
--   prefix        start of the names of the windows
--   makers        name of a view -> maker(page, build), which makes the windows in page.root and sets page.update(), for a
--                 view with another key, and maybe page.frame(), for each picture
--   back()        for Escape and the button for going back
--   leave(menu), return_to(menu)      fade the page of the game out from which the player comes, and in again
--
-- The result has view, the last view, and show(view), which has to run for each picture of the menu. show(nil) closes the
-- page. row(id) gives a row of the view. press(id) and change(id, by) give handlers, which look for the row again, because
-- the rows are new ones for each picture.
function pages.new(options)
    local owner = {own_pages = {}, back = options.back}
    all_owners[#all_owners + 1] = owner

    function owner.row(id)
        for _, row in ipairs(owner.view and owner.view.rows or {}) do
            if row.id == id then return row end
        end
    end
    function owner.press(id)
        return function()
            local row = owner.row(id)
            if row and row.press then row.press() end
        end
    end
    function owner.change(id, by)
        return function()
            local row = owner.row(id)
            if row and row.change then row.change(by) end
        end
    end

    local function get_page(name)
        local page = owner.own_pages[name]
        if page then return page end
        local window_name = options.prefix .. name
        page = {owner = owner, name = name, root = gui.create(mhk4.program().root_window, "DefaultWindow", window_name, {
            InheritsAlpha = "False", UnifiedMaxSize = "{{1,0},{1,0}}", UnifiedAreaRect = "{{0,0},{0,0},{1,0},{1,0}}",
            Visible = "False",
        })}
        options.makers[name](page, pages.builder(window_name))
        owner.own_pages[name] = page
        return page
    end

    local function update(page)
        if page.key ~= owner.view.key then
            page.key = owner.view.key
            page.update()
        end
        if page.frame then page.frame() end
    end

    function owner.show(view)
        owner.view = view
        local menu = mhk4.program().menu
        if menu == nil or shown and shown.owner ~= owner then return end
        if view and not shown and menu.fade_in ~= nil then
            -- After a race the menu starts with a page of its own.
            gui.show(menu.fade_in, false)
            local page = get_page(view.name)
            update(page)
            fade_in(menu, page.root)
            shown = page
        end
        if menu.fade_in == nil and menu.fade_out == nil then
            local page = view and get_page(view.name) or nil
            if page ~= shown then
                if shown then pages.fade_out(menu, shown.root) else options.leave(menu) end
                if page then
                    page.key = nil
                    update(page)
                    fade_in(menu, page.root)
                else
                    options.return_to(menu)
                end
                shown = page
            end
        end
        if view and shown and shown.name == view.name then update(shown) end
    end

    return owner
end

idlemod.hook(symbols.update_menu, function(original, menu)
    if shown and menu.input.escape ~= 0 then
        menu.input.escape = 0
        if menu.fade_in == nil and menu.fade_out == nil then shown.owner.back() end
    end
    return original(menu)
end)

-- The menu also takes its pictures with it.
idlemod.hook(symbols.delete_menu, function(original, menu)
    for _, owner in ipairs(all_owners) do
        for _, page in pairs(owner.own_pages) do gui.destroy(page.root) end
        owner.own_pages, owner.view = {}, nil
    end
    shown = nil
    original(menu)
end)

-- Parts that several pages have. Each function makes the windows and returns one that shows the current view in them.

-- Title, error and the button for going back
function pages.add_frame(page, build)
    local root, owner = page.root, page.owner
    local title = build.label(root, {0.1, 0.0255, 0.9, 0.0895}, 34, "HorzCentred", YELLOW)
    local message = build.label(root, {0.27, 0.9, 0.73, 0.975}, 26, "HorzCentred", YELLOW)
    build.round_button(root, "{{0,10},{0.895,0},{0.08,0},{1,-10}}", "ArrowLeft", owner.back)
    local back = build.label(root, "{{0.08,10},{0.895,0},{0.27,0},{1,-10}}", 26)
    return function()
        gui.set_text(title, owner.view.title)
        gui.set_text(message, owner.view.message or "")
        gui.set_text(back, owner.view.back)
    end
end

-- The picture of the driver between two arrows, and the name below
function pages.add_driver(page, build, top)
    local root, owner = page.root, page.owner
    local image = build.image(root, {0.0879, top, 0.3818, top + 0.3238})
    build.arrow(root, {0.0295, top + 0.2186, 0.0783, top + 0.2828}, "Left", owner.change("driver", -1))
    build.arrow(root, {0.392, top + 0.2186, 0.4408, top + 0.2828}, "Right", owner.change("driver", 1))
    local name = build.label(root, {0.0879, top + 0.33, 0.3818, top + 0.395}, 26, "HorzCentred")
    return function()
        local row = owner.row("driver")
        gui.set(image, "Image", ("set:Portraits image:%s_Large_Normal"):format(pages.DRIVER_IMAGES[row.driver]))
        gui.set_text(name, row.value)
    end
end

-- A label and a field below it for typing. The windows of the game take the letters. The shared code gets the text, and
-- what it does not take goes away. This returns two functions, for a new view and for each picture.
function pages.add_input(page, build, id, area, length)
    local owner, text = page.owner, nil
    local left, top, right = unpack(area)
    local label = build.label(page.root, {left, top, right, top + 0.062}, 26)
    local edit = build.edit(page.root, {left, top + 0.065, right, top + 0.133}, length)
    local function update() gui.set_text(label, owner.row(id).label) end
    local function frame()
        local row, typed = owner.row(id), gui.text(edit)
        if text and typed ~= text then
            text = typed
            row.set(typed)
        elseif row.value ~= text then
            text = row.value
            gui.set_text(edit, row.value)
        end
    end
    return update, frame
end

return pages
