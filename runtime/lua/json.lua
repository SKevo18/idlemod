-- JSON for the network and for saved data. An empty table becomes an object, and null becomes nil.

local json = {}

local ESCAPES = {['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t"}

local function encode_text(text)
    return '"' .. text:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"'
end

function json.encode(value)
    local kind = type(value)
    if kind == "string" then return encode_text(value) end
    if kind == "boolean" then return tostring(value) end
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then error("JSON has no such number") end
        return ("%.14g"):format(value)
    end
    if kind ~= "table" then error("JSON has no " .. kind) end
    local parts = {}
    if #value > 0 then
        for i, item in ipairs(value) do parts[i] = json.encode(item) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    for key, item in pairs(value) do parts[#parts + 1] = encode_text(key) .. ":" .. json.encode(item) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function utf8(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64) end
    if code < 0x10000 then
        return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
    end
    return string.char(0xF0 + math.floor(code / 262144), 0x80 + math.floor(code / 4096) % 64,
                       0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
end

local decode_value

local function skip(text, at) return text:find("[^ \t\r\n]", at) or #text + 1 end

local function decode_text(text, at)
    local parts = {}
    while true do
        local stop = text:find('["\\]', at) or error("text without an end")
        parts[#parts + 1] = text:sub(at, stop - 1)
        if text:sub(stop, stop) == '"' then return table.concat(parts), stop + 1 end
        local escape = text:sub(stop + 1, stop + 1)
        at = stop + 2
        if escape == "u" then
            local code = tonumber(text:match("^%x%x%x%x", at), 16)
            at = at + 4
            local low = code >= 0xD800 and code < 0xDC00 and text:match("^\\u([dD][c-fC-F]%x%x)", at)
            if low then code, at = 0x10000 + (code - 0xD800) * 1024 + tonumber(low, 16) - 0xDC00, at + 6 end
            parts[#parts + 1] = utf8(code)
        else
            parts[#parts + 1] = ESCAPES[escape] or error("bad escape")
        end
    end
end

-- Reads what is between the brackets of a list or an object.
local function decode_items(text, at, close, depth)
    local result, count = {}, 0
    at = skip(text, at)
    if text:sub(at, at) == close then return result, at + 1 end
    while true do
        local key
        count = count + 1
        if close == "}" then
            if text:sub(at, at) ~= '"' then error("bad key") end
            key, at = decode_text(text, at + 1)
            at = skip(text, at)
            if text:sub(at, at) ~= ":" then error("no colon") end
            at = skip(text, at + 1)
        end
        result[key or count], at = decode_value(text, at, depth + 1)
        at = skip(text, at)
        local next = text:sub(at, at)
        if next == close then return result, at + 1 end
        if next ~= "," then error("no comma") end
        at = skip(text, at + 1)
    end
end

function decode_value(text, at, depth)
    if depth > 20 then error("too deep") end
    local first = text:sub(at, at)
    if first == "{" then return decode_items(text, at + 1, "}", depth) end
    if first == "[" then return decode_items(text, at + 1, "]", depth) end
    if first == '"' then return decode_text(text, at + 1) end
    local word = text:match("^%a+", at)
    if word == "true" then return true, at + 4 end
    if word == "false" then return false, at + 5 end
    if word == "null" then return nil, at + 4 end
    local number = text:match("^-?%d[%d.eE+-]*", at)
    return tonumber(number) or error("bad value"), at + #number
end

-- Fails for text that is not JSON.
function json.decode(text)
    local value, at = decode_value(text, skip(text, 1), 1)
    if skip(text, at) <= #text then error("text after the end") end
    return value
end

return json
