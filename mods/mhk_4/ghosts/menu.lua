-- The leaderboard with the windows of the game. Its button is on the page with the best times of single races, which has the
-- same tracks, classes and laps, and on the page "Einzelrennen", which needs a profile.

local ghosts = require "online.ghosts"
local pages = require "games.mhk_4.pages"
local mhk4 = idlemod.game
local gui, symbols = mhk4.gui, mhk4.symbols

local YELLOW, WHITE = pages.YELLOW, pages.WHITE
local ROWS = 10

local show_single_page = idlemod.func(symbols.show_single_page)
local hide_single_page = idlemod.func(symbols.hide_single_page)
local show_highscores_page = idlemod.func(symbols.show_highscores_page)
local next_track = idlemod.func(symbols.next_track)
local next_class = idlemod.func(symbols.next_class)
local next_laps = idlemod.func(symbols.next_laps)

-- The page of the game from which the player came, and what it showed: {is_single, track, class, laps}
local origin

local function open_from_highscores()
    local menu = mhk4.program().menu
    local laps = menu.highscores_laps
    origin = {track = menu.highscores_track, class = menu.highscores_class, laps = (laps == 5 or laps == 8) and laps or 3}
    ghosts.open(origin.track + 1, origin.class + 1, origin.laps)
end

local function open_from_single()
    local menu = mhk4.program().menu
    origin = {is_single = true, track = menu.single_track, class = menu.single_class, laps = menu.single_laps}
    ghosts.open(origin.track + 1, origin.class + 1, origin.laps)
end

local function leave(menu)
    if origin.is_single then hide_single_page(menu) else pages.fade_out(menu, menu.highscores_page) end
end

local function return_to(menu)
    if not origin.is_single then
        menu.highscores_track, menu.highscores_class, menu.highscores_laps = origin.track, origin.class, origin.laps
        return show_highscores_page(menu, 1)
    end
    show_single_page(menu)
    -- The page starts with the first ones again, and its arrows also change the pictures and texts.
    for field, go_on in pairs {track = next_track, class = next_class, laps = next_laps} do
        for _ = 1, #pages.TRACK_IMAGES do
            if menu["single_" .. field] == origin[field] then break end
            go_on(menu, nil)
        end
    end
end

-- A value between two arrows
local function add_choice(page, build, id, area)
    local owner, root = page.owner, page.root
    local left, top, right = unpack(area)
    build.arrow(root, {left, top, left + 0.049, top + 0.064}, "Left", owner.change(id, -1))
    build.arrow(root, {right - 0.049, top, right, top + 0.064}, "Right", owner.change(id, 1))
    local label = build.label(root, {left + 0.049, top, right - 0.049, top + 0.064}, 26, "HorzCentred")
    return function()
        local row = owner.row(id)
        gui.set_text(label, id == "laps" and row.value .. " " .. row.label or row.value)
    end
end

local function add_list(page, build, area)
    local owner = page.owner
    local frame = build.image(page.root, area, true, true)
    local lines, list, total = {}, nil, nil
    local first = 0 -- entries above the first line
    for i = 1, ROWS do
        local y = 0.02 + (i - 1) * 0.096
        local bottom = y + 0.096
        local area_of_line = {0.015, y, 0.91, bottom}
        lines[i] = {
            highlight = build.image(frame, area_of_line),
            rank = build.label(frame, {0.01, y, 0.115, bottom}, 18, "RightAligned"),
            image = build.image(frame, {0.13, y + 0.005, 0.19, bottom - 0.005}),
            name = build.label(frame, {0.205, y, 0.58, bottom}, 18),
            code = build.label(frame, {0.58, y, 0.75, bottom}, 18, "LeftAligned", "FFA0A0C0"),
            time = build.label(frame, {0.73, y, 0.905, bottom}, 18, "RightAligned"),
        }
        gui.set(lines[i].highlight, "Image", "set:Speed image:SemiTransparentBrush")
        gui.show(lines[i].highlight, false)
        -- A button only works in front of everything else, so it is invisible.
        lines[i].button = build.picture_button(frame, area_of_line, pages.NOTHING, function() list.press(first + i) end)
    end
    local scrollbar = build.scrollbar(frame, {0.92, 0.02, 0.99, 0.98})
    for property, value in pairs {PageSize = ROWS, StepSize = 1, OverlapSize = 1} do
        gui.set(scrollbar, property, tostring(value))
    end
    local function scroll_to(position) gui.set(scrollbar, "ScrollPosition", ("%.2f"):format(position)) end
    gui.on_wheel(frame, function(change) scroll_to(gui.scroll_position(scrollbar) - 1.5 * change) end) -- 3 lines for a notch

    local function show(line, entry)
        gui.set_text(line.rank, entry and entry.rank .. "." or "")
        gui.set(line.image, "Image", entry and "set:PortraitsSmall image:" .. pages.DRIVER_IMAGES[entry.driver] or pages.NOTHING)
        gui.set_text(line.name, entry and entry.name or "")
        gui.set(line.name, "TextColours", pages.colours(entry and entry.is_ghost and YELLOW or WHITE))
        gui.set_text(line.code, entry and entry.code or "")
        gui.set_text(line.time, entry and entry.time or "")
    end

    -- Runs for each picture, but only what changed makes CEGUI draw a window again.
    return function()
        if list ~= owner.view.list then
            list, total = owner.view.list, nil
            scroll_to(0)
        end
        if total ~= (list.total or 0) then
            total = list.total or 0
            gui.set(scrollbar, "DocumentSize", tostring(total))
        end
        first = math.floor(gui.scroll_position(scrollbar) + 0.5)
        for i, line in ipairs(lines) do
            local entry = list.get(first + i)
            local is_ghost = entry and entry.is_ghost
            if line.entry ~= entry or line.is_ghost ~= is_ghost then
                line.entry, line.is_ghost = entry, is_ghost
                show(line, entry)
            end
            local is_hovered = entry ~= nil and gui.is_hovered(line.button)
            if line.is_hovered ~= is_hovered then
                line.is_hovered = is_hovered
                gui.show(line.highlight, is_hovered)
            end
        end
    end
end

local makers = {}

function makers.ghosts(page, build)
    local root, owner = page.root, page.owner
    local updates = {
        pages.add_frame(page, build), pages.add_driver(page, build, 0.105),
        add_choice(page, build, "track", {0.48, 0.105, 0.97}), add_choice(page, build, "class", {0.48, 0.175, 0.72}),
        add_choice(page, build, "laps", {0.73, 0.175, 0.97}), add_choice(page, build, "show", {0.48, 0.245, 0.97}),
    }
    local update_name, name_frame = pages.add_input(page, build, "name", {0.03, 0.51, 0.44}, 16)
    updates[#updates + 1] = update_name
    local submit = build.button(root, {0.03, 0.68, 0.44, 0.755}, owner.press("submit"), 18)
    local alone = build.button(root, {0.03, 0.775, 0.44, 0.85}, owner.press("alone"))
    local update_list = add_list(page, build, {0.48, 0.325, 0.97, 0.88})

    function page.update()
        for _, update in ipairs(updates) do update() end
        local row = owner.row("submit")
        gui.show(submit, row ~= nil)
        if row then gui.set_text(submit, ("%s: %s"):format(row.label, row.value)) end
        gui.set_text(alone, owner.row("alone").label)
    end

    function page.frame()
        name_frame()
        update_list()
    end
end

local owner = pages.new {prefix = "Ghosts_", makers = makers, back = ghosts.back, leave = leave, return_to = return_to}

local function add_button(name, page, area, handler)
    gui.set_text(pages.builder(name).button(page, area, handler), "Geister")
end

idlemod.hook(symbols.create_highscores_page, function(original, menu)
    original(menu)
    add_button("HighscoresSingle/Ghosts", menu.highscores_page, {0.805, 0.665, 0.982, 0.74}, open_from_highscores)
end)

idlemod.hook(symbols.create_single_page, function(original, menu)
    original(menu)
    add_button("SingleRace/Ghosts", menu.single_page, {0.37, 0.9, 0.63, 0.975}, open_from_single)
end)

return {show = owner.show}
