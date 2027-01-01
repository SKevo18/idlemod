-- Pages of mods in the menu of Moorhuhn Kart Thunder. All mods share it, because only one page can be there at a time
-- and only one script may answer Escape.

local mhk4 = require "games.mhk_4"
local builder = require "games.mhk_4.ui.builder"
local gui, symbols = mhk4.gui, mhk4.symbols

local pages = {}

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
--   makers        name of a view -> maker(page, build), which makes the windows in page.root and sets page.update(),
--                 for a view with another key, and maybe page.frame(), for each picture
--   back()        for Escape and the button for going back
--   leave(menu), return_to(menu)      fade the page of the game out from which the player comes, and in again
--
-- The result has view, the last view, and show(view), which has to run for each picture of the menu. show(nil) closes
-- the page. row(id) gives a row of the view. press(id) and change(id, by) give handlers, which look for the row again,
-- because the rows are new ones for each picture.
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
        local root = gui.create(mhk4.program().root_window, "DefaultWindow", window_name, {
            InheritsAlpha = "False", UnifiedMaxSize = "{{1,0},{1,0}}", UnifiedAreaRect = "{{0,0},{0,0},{1,0},{1,0}}",
            Visible = "False",
        })
        page = {owner = owner, name = name, root = root}
        options.makers[name](page, builder.new(window_name))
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

restomod.hook(symbols.update_menu, function(original, menu)
    if shown and menu.input.escape ~= 0 then
        menu.input.escape = 0
        if menu.fade_in == nil and menu.fade_out == nil then shown.owner.back() end
    end
    return original(menu)
end)

-- The menu also takes its pictures with it.
restomod.hook(symbols.delete_menu, function(original, menu)
    for _, owner in ipairs(all_owners) do
        for _, page in pairs(owner.own_pages) do gui.destroy(page.root) end
        owner.own_pages, owner.view = {}, nil
    end
    shown = nil
    original(menu)
end)

return pages
