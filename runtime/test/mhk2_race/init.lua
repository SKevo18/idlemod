-- Test only: Moorhuhn Kart 2 drives itself. Pictures of the menu, then a race in which each of the six computer karts
-- gets another item and fires it, a log line for every item used and for what became active, and the end of the game.
local ffi = require "ffi"
local mhk2 = idlemod.game
local seconds = tonumber(os.getenv("IDLEMOD_TEST_SECONDS") or 60)

ffi.cdef [[
void *__stdcall GetCurrentProcess(void);
int __stdcall TerminateProcess(void *, unsigned);
int __stdcall QueryPerformanceCounter(int64_t *);
int __stdcall QueryPerformanceFrequency(int64_t *);
typedef struct { uint32_t format, type, usage, pool, size, samples, width, height; } surface_desc;
typedef struct { int32_t pitch; uint8_t *bits; } locked_rect;
]]
local C = ffi.C

local ticks = ffi.new("int64_t[1]")
C.QueryPerformanceFrequency(ticks)
local ticks_per_second = tonumber(ticks[0])
local function now()
    C.QueryPerformanceCounter(ticks)
    return tonumber(ticks[0]) / ticks_per_second
end

local function method(object, index, ctype)
    return ffi.cast(ctype, ffi.cast("void ***", object)[0][index])
end

-- Saves the Direct3D 8 back buffer. A copy of the window would be black.
local function picture(name)
    local function check(result, what)
        if result < 0 then error(("%s: 0x%08X"):format(what, result % 2 ^ 32)) end
    end
    local release = "unsigned long (__stdcall *)(void *)"
    local device = ffi.cast("void **", 0x87CBD0)[0]
    local out = ffi.new("void *[1]")
    check(method(device, 16, "long (__stdcall *)(void *, unsigned, int, void **)")(device, 0, 0, out), "GetBackBuffer")
    local back = out[0]
    local desc = ffi.new("surface_desc")
    check(method(back, 8, "long (__stdcall *)(void *, surface_desc *)")(back, desc), "GetDesc")
    check(method(device, 27, "long (__stdcall *)(void *, unsigned, unsigned, uint32_t, void **)")(
        device, desc.width, desc.height, desc.format, out), "CreateImageSurface")
    local image = out[0]
    check(method(device, 28, "long (__stdcall *)(void *, void *, void *, unsigned, void *, void *)")(
        device, back, nil, 0, image, nil), "CopyRects")
    local rect = ffi.new("locked_rect")
    check(method(image, 9, "long (__stdcall *)(void *, locked_rect *, void *, unsigned long)")(image, rect, nil, 0x10),
          "LockRect")

    local depth = (desc.format == 21 or desc.format == 22) and 4 or 2
    local row, size = desc.width * depth, desc.width * depth * desc.height
    local rows = {}
    for y = 0, desc.height - 1 do rows[#rows + 1] = ffi.string(rect.bits + y * rect.pitch, row) end
    method(image, 10, "long (__stdcall *)(void *)")(image)
    method(image, 2, release)(image)
    method(back, 2, release)(back)

    -- BI_BITFIELDS with the masks of X8R8G8B8 or R5G6B5
    local masks = depth == 4 and {0xFF0000, 0xFF00, 0xFF} or {0xF800, 0x7E0, 0x1F}
    local file = assert(io.open(name .. ".bmp", "wb"))
    file:write("BM", ffi.string(ffi.new("uint32_t[3]", 66 + size, 0, 66), 12),
               ffi.string(ffi.new("uint32_t[13]", {40, desc.width, 2 ^ 32 - desc.height, 1 + depth * 8 * 65536, 3, size,
                                                   0, 0, 0, 0, masks[1], masks[2], masks[3]}), 52), unpack(rows))
    file:close()
    idlemod.log("picture: %s.bmp, %dx%d, format %d", name, desc.width, desc.height, desc.format)
end

-- Computer karts fire an item with a chance of 1 in 800 per frame. Here they fire at once.
idlemod.patch(0x43A5E5, "68 20 03 00 00", "68 01 00 00 00")

local lua_time, lua_frames = 0, 0

local function run()
    local function wait(frames) for _ = 1, frames do coroutine.yield() end end

    while not mhk2.menu() or not mhk2.parameters() do coroutine.yield() end
    wait(200)
    local settings = mhk2.settings()
    if settings then
        idlemod.log("karts.txt: rocket speed %g, rocket life time %g", settings.rocket_speed, settings.rocket_life_time)
    end
    picture("menu")

    local p = mhk2.parameters()
    p.mode, p.engine_class, p.track, p.championship = 1, 2, 3, 2
    for i = 0, 3 do p.tracks[i] = i end
    idlemod.log("starting a race")
    mhk2.start_race(mhk2.menu())

    while not mhk2.car_manager() or mhk2.car_manager().race_time < 0.2 do coroutine.yield() end
    settings = mhk2.settings()
    idlemod.log("race with %d karts; rocket speed %g, rocket life time %g", #mhk2.cars(), settings.rocket_speed,
                settings.rocket_life_time)

    local held, active, next_picture, frames, started = {}, {}, 5, 0, now()
    local next_rate, items_given = 5, false
    while mhk2.car_manager().race_time < seconds do
        local time = mhk2.car_manager().race_time
        for i, car in ipairs(mhk2.cars()) do
            if i > 1 and time >= 2 and not items_given then car.held_item = i - 2 end
            if held[i] and held[i] >= 0 and car.held_item < 0 then
                idlemod.log("%.1f s: kart %d used %s", time, i - 1, mhk2.item_names[held[i]])
            end
            if active[i] and active[i] ~= car.active_item and car.active_item >= 0 then
                idlemod.log("%.1f s: kart %d has %s active, pull x%g", time, i - 1, mhk2.item_names[car.active_item],
                            car.vehicle.accel_factor)
            end
            held[i], active[i] = car.held_item, car.active_item
        end
        items_given = items_given or time >= 2
        if time >= next_picture then
            picture(("race%02d"):format(next_picture))
            next_picture = next_picture + 15
        end
        frames = frames + 1
        if time >= next_rate then
            idlemod.log("%.0f s: %.0f frames per second, %.3f ms of Lua per frame", time, frames / (now() - started),
                        lua_time / lua_frames * 1000)
            next_rate, frames, started, lua_time, lua_frames = next_rate + 5, 0, now(), 0, 0
        end
        coroutine.yield()
    end
    idlemod.log("done")
    C.TerminateProcess(C.GetCurrentProcess(), 0)
end

local test = coroutine.create(run)
mhk2.on_frame(function()
    local start = now()
    local ok, message = coroutine.resume(test)
    lua_time, lua_frames = lua_time + now() - start, lua_frames + 1
    if not ok then error(debug.traceback(test, message)) end
end)
