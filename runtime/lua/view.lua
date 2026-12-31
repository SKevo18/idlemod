-- Parts of views. A view says what a screen of a mod contains, and each game shows it with its own menus and fonts.
-- multiplayer.lua and ghosts.lua describe their views.

local view = {}

-- The number of letters of a text in UTF-8.
function view.letters(text) return select(2, text:gsub("[^\128-\191]", "")) end

function view.without_last_letter(text) return (text:gsub("[^\128-\191][\128-\191]*$", "")) end

-- Cuts a text to a number of letters and removes what no name can have.
function view.clean(text, limit)
    text = text:gsub("%c", "")
    while view.letters(text) > limit do text = view.without_last_letter(text) end
    return text
end

function view.clock(seconds)
    if not seconds or seconds <= 0 then return "-" end
    local hundredths = math.floor(seconds * 100 + 0.01) -- the times of the games are not exact, 61.23 can be 61.229996
    return ("%d:%02d.%02d"):format(math.floor(hundredths / 6000), math.floor(hundredths / 100) % 60, hundredths % 100)
end

-- A row for a text input with a number of letters as its limit. It can get several letters before the next view.
function view.input(id, label, limit, get, set)
    return {id = id, label = label, value = get(), set = set,
            type = function(typed) if view.letters(get()) + view.letters(typed) <= limit then set(get() .. typed) end end,
            erase = function() set(view.without_last_letter(get())) end}
end

-- A row for a choice between count things that goes on at the other end. set(n) gets the next position.
function view.choice(id, label, count, position, name, set)
    return {id = id, label = label, value = name,
            change = function(by) set((position - 1 + by) % count + 1) end}
end

-- Everything of the rows that can be seen, as one text.
function view.key_of_rows(rows)
    local parts = {}
    for i, row in ipairs(rows) do
        parts[i] = row.id .. "\1" .. row.label .. "\1" .. (row.value or "") .. (row.is_marked and "\1*" or "")
            .. (row.press and "p" or "") .. (row.change and "c" or "")
    end
    return table.concat(parts, "\n")
end

return view
