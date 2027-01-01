-- Rows of views. A view says what a screen of a mod contains, and each game shows it with its own menus and fonts.
-- online/multiplayer and online/ghosts describe their views.

local text = require "lib.text"

local rows = {}

-- A row for a text input with a number of letters as its limit. It can get several letters before the next view.
function rows.input(id, label, limit, get, set)
    return {id = id, label = label, value = get(), set = set,
            type = function(typed) if text.letters(get()) + text.letters(typed) <= limit then set(get() .. typed) end end,
            erase = function() set(text.without_last_letter(get())) end}
end

-- A row for a choice between count things that goes on at the other end. set(n) gets the next position.
function rows.choice(id, label, count, position, name, set)
    return {id = id, label = label, value = name,
            change = function(by) set((position - 1 + by) % count + 1) end}
end

-- Everything of the rows that can be seen, as one text.
function rows.key_of(list)
    local parts = {}
    for i, row in ipairs(list) do
        parts[i] = row.id .. "\1" .. row.label .. "\1" .. (row.value or "") .. (row.is_marked and "\1*" or "")
            .. (row.press and "p" or "") .. (row.change and "c" or "")
    end
    return table.concat(parts, "\n")
end

return rows
