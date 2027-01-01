-- Test only: Moorhuhn Kart 2 drives itself. Pictures of the menu, then a race in which each of the six computer karts
-- gets another item and fires it, a log line for every item used and for what became active, and the end of the game.
local ffi = require "ffi"
local mhk2 = restomod.game
local seconds = tonumber(os.getenv("RESTOMOD_TEST_SECONDS") or 60)

ffi.cdef [[
void *__stdcall GetCurrentProcess(void);
int __stdcall TerminateProcess(void *, unsigned);
int __stdcall QueryPerformanceCounter(int64_t *);
int __stdcall QueryPerformanceFrequency(int64_t *);
]]
local C = ffi.C

local ticks = ffi.new("int64_t[1]")
C.QueryPerformanceFrequency(ticks)
local ticks_per_second = tonumber(ticks[0])
local function now()
    C.QueryPerformanceCounter(ticks)
    return tonumber(ticks[0]) / ticks_per_second
end

local function picture(name) restomod.screenshot(name .. ".bmp") end

-- Computer karts fire an item with a chance of 1 in 800 per frame. Here they fire at once.
restomod.patch(0x43A5E5, "68 20 03 00 00", "68 01 00 00 00")

local lua_time, lua_frames = 0, 0

local function run()
    local function wait(frames) for _ = 1, frames do coroutine.yield() end end

    while not mhk2.menu() or not mhk2.parameters() do coroutine.yield() end
    wait(200)
    local settings = mhk2.settings()
    if settings then
        restomod.log("karts.txt: rocket speed %g, rocket life time %g", settings.rocket_speed, settings.rocket_life_time)
    end
    picture("menu")

    local p = mhk2.parameters()
    p.mode, p.engine_class, p.track, p.championship = 1, 2, 3, 2
    for i = 0, 3 do p.tracks[i] = i end
    restomod.log("starting a race")
    mhk2.start_race(mhk2.menu())

    while not mhk2.car_manager() or mhk2.car_manager().race_time < 0.2 do coroutine.yield() end
    settings = mhk2.settings()
    restomod.log("race with %d karts; rocket speed %g, rocket life time %g", #mhk2.cars(), settings.rocket_speed,
                settings.rocket_life_time)

    local held, active, next_picture, frames, started = {}, {}, 5, 0, now()
    local next_rate, items_given = 5, false
    while mhk2.car_manager().race_time < seconds do
        local time = mhk2.car_manager().race_time
        for i, car in ipairs(mhk2.cars()) do
            if i > 1 and time >= 2 and not items_given then car.held_item = i - 2 end
            if held[i] and held[i] >= 0 and car.held_item < 0 then
                restomod.log("%.1f s: kart %d used %s", time, i - 1, mhk2.item_names[held[i]])
            end
            if active[i] and active[i] ~= car.active_item and car.active_item >= 0 then
                restomod.log("%.1f s: kart %d has %s active, pull x%g", time, i - 1, mhk2.item_names[car.active_item],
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
            restomod.log("%.0f s: %.0f frames per second, %.3f ms of Lua per frame", time, frames / (now() - started),
                        lua_time / lua_frames * 1000)
            next_rate, frames, started, lua_time, lua_frames = next_rate + 5, 0, now(), 0, 0
        end
        coroutine.yield()
    end
    restomod.log("done")
    C.TerminateProcess(C.GetCurrentProcess(), 0)
end

local test = coroutine.create(run)
restomod.on_frame(function()
    local start = now()
    local ok, message = coroutine.resume(test)
    lua_time, lua_frames = lua_time + now() - start, lua_frames + 1
    if not ok then error(debug.traceback(test, message)) end
end)
