-- Texts in UTF-8.

local text = {}

-- The number of letters.
function text.letters(value) return select(2, value:gsub("[^\128-\191]", "")) end

function text.without_last_letter(value) return (value:gsub("[^\128-\191][\128-\191]*$", "")) end

-- Cuts a text that a player typed to a number of letters, and removes what no name can have.
function text.clean(value, limit)
    value = value:gsub("%c", "")
    while text.letters(value) > limit do value = text.without_last_letter(value) end
    return value
end

-- Cuts a text to a number of letters or fills it with spaces.
function text.fit(value, width)
    local length, cut = 0, #value
    for position in value:gmatch("()[^\128-\191]") do
        if length == width then
            cut = position - 1
            break
        end
        length = length + 1
    end
    return value:sub(1, cut) .. (" "):rep(width - length)
end

-- The time of a lap or a race, such as 1:28.05.
function text.clock(seconds)
    if not seconds or seconds <= 0 then return "-" end
    local hundredths = math.floor(seconds * 100 + 0.01) -- the times of the games are not exact, 61.23 can be 61.229996
    return ("%d:%02d.%02d"):format(math.floor(hundredths / 6000), math.floor(hundredths / 100) % 60, hundredths % 100)
end

return text
