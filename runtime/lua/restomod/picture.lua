-- The pictures that the game shows.

local ffi = require "ffi"
local core = require "restomod.core"
local new_event = require "restomod.event"
local overlay = require "restomod.overlay"

local picture = {}

local frame = new_event()
overlay.listen("frame", function() frame.fire() end)

-- on_frame(function() ... end) runs before the game shows a picture.
function picture.on_frame(handler)
    frame.add(handler)
    overlay.start()
end

-- Draw on the next picture, from on_frame or from a hook that runs while the game draws. Colors are 0xAARRGGBB.
picture.draw = {
    rectangle = core.rectangle,   -- x, y, width, height, color, color at the bottom
    text = core.text,             -- x, y, text, size in pixels, bold, color; returns the width
    text_width = core.text_width, -- text, size, bold
}

-- Width and height of the picture. Both are 0 before the first one.
function picture.screen()
    local width, height = core.screen()
    return width, height
end

-- The view and the projection of the last scene, for games that give them to Direct3D. Each is a const float * to 16
-- floats, as in D3DMATRIX. Returns nil if there was no scene yet.
function picture.transforms()
    local view, projection = core.transforms()
    if view then return ffi.cast("const float *", view), ffi.cast("const float *", projection) end
end

-- screenshot(path) saves the next picture, with the console if it is open, as a BMP file.
picture.screenshot = core.screenshot

return picture
