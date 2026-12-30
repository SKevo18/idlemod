-- A kart has one place for the effect that runs: 2 siren, 3 shield or 7 turbo, and the seconds left. This mod gives each
-- kart two more places. The new code below lets the game handle the three places of a kart one after the other.
local ffi = require "ffi"
local mhk2 = idlemod.game
local NONE = mhk2.items.none

ffi.cdef [[
typedef struct { int32_t item; float time; } mhk2_effect;
typedef struct {
    mhk2_effect more[16][2];     /* by the number of the kart */
    int32_t places_left;
    uint8_t _104[4096 - 260];    /* code next to data that changes is slow in Wine */
    uint8_t code[256];
} mhk2_effects;
void *__stdcall VirtualAlloc(void *, size_t, uint32_t, uint32_t);
]]
local effects = ffi.cast("mhk2_effects *", ffi.C.VirtualAlloc(nil, ffi.sizeof("mhk2_effects"), 0x3000, 0x40))
for number = 0, 15 do
    for i = 0, 1 do effects.more[number][i].item = NONE end
end

local function address(pointer) return tonumber(ffi.cast("uintptr_t", pointer)) end

local function hex(number)
    return (ffi.string(ffi.new("uint32_t[1]", number), 4):gsub(".", function(c) return ("%02X "):format(c:byte()) end))
end

-- esi is the kart in all of it. Each part ends with the instruction that its jump replaced.
local code = ([[
    C7 05 LEFT 03 00 00 00   -- update:  mov  [places_left], 3
    EB 43                    --          jmp  place
    83 3D LEFT 00            -- next:    cmp  [places_left], 0       (0 if the game skipped the effects)
    74 4C                    --          je   done
    8B 8E 04 03 00 00        --          mov  ecx, [esi+304h]        the number of the kart
    C1 E1 04                 --          shl  ecx, 4
    81 C1 MORE               --          add  ecx, more
    8B 86 74 02 00 00        --          mov  eax, [esi+274h]        the places move on by one: item
    87 41 08                 --          xchg eax, [ecx+8]
    87 01                    --          xchg eax, [ecx]
    89 86 74 02 00 00        --          mov  [esi+274h], eax
    8B 86 78 02 00 00        --          mov  eax, [esi+278h]        and time
    87 41 0C                 --          xchg eax, [ecx+12]
    87 41 04                 --          xchg eax, [ecx+4]
    89 86 78 02 00 00        --          mov  [esi+278h], eax
    FF 0D LEFT               --          dec  [places_left]
    74 12                    --          je   done                   each place is back where it was
    BD 00 00 80 3F           -- place:   mov  ebp, 1.0
    8B 86 74 02 00 00        --          mov  eax, [esi+274h]
    B9 E1 32 43 00           --          mov  ecx, 4332E1h
    FF E1                    --          jmp  ecx
    8B 86 DC 01 00 00        -- done:    mov  eax, [esi+1DCh]
    B9 23 39 43 00           --          mov  ecx, 433923h
    FF E1                    --          jmp  ecx
    53                       -- draw:    push ebx
    8B 9E 04 03 00 00        --          mov  ebx, [esi+304h]
    C1 E3 04                 --          shl  ebx, 4
    81 C3 MORE               --          add  ebx, more
    8B 0B                    --          mov  ecx, [ebx]
    E8 16 00 00 00           --          call draw_one
    8B 4B 08                 --          mov  ecx, [ebx+8]
    E8 0E 00 00 00           --          call draw_one
    5B                       --          pop  ebx
    8B 86 74 02 00 00        --          mov  eax, [esi+274h]
    B9 C3 E6 42 00           --          mov  ecx, 42E6C3h
    FF E1                    --          jmp  ecx
    83 E9 02                 -- draw_one: sub ecx, 2
    74 0B                    --          je   siren
    49                       --          dec  ecx
    75 23                    --          jne  nothing
    8B 8E 10 03 00 00        --          mov  ecx, [esi+310h]        the bubble of the shield
    EB 06                    --          jmp  object
    8B 8E 14 03 00 00        -- siren:   mov  ecx, [esi+314h]        the light of the siren
    51                       -- object:  push ecx
    8B 11                    --          mov  edx, [ecx]
    FF 52 28                 --          call [edx+28h]              its distance
    58                       --          pop  eax
    51                       --          push ecx
    D9 1C 24                 --          fstp [esp]
    50                       --          push eax
    89 F9                    --          mov  ecx, edi
    BA 50 C6 47 00           --          mov  edx, 47C650h           draws it later, sorted by distance
    FF D2                    --          call edx
    C3                       -- nothing: ret
]]):gsub("%-%-[^\n]*", ""):gsub("LEFT", hex(address(effects) + ffi.offsetof("mhk2_effects", "places_left")))
   :gsub("MORE", hex(address(effects))):gsub("%s+", ""):gsub("%x%x", function(b) return string.char(tonumber(b, 16)) end)
ffi.copy(effects.code, code, #code)

local function jump(from, old, offset)
    idlemod.patch(from, old, "E9 " .. hex(address(effects.code) + offset - (from + 5)) .. "90")
end
jump(0x4332DB, "8B 86 74 02 00 00", 0x00) -- update
jump(0x43391D, "8B 86 DC 01 00 00", 0x0C) -- next
jump(0x42E6BD, "8B 86 74 02 00 00", 0x6E) -- draw

local function swap(car, place)
    car.active_item, place.item = place.item, car.active_item
    car.active_item_time, place.time = place.time, car.active_item_time
end

local running = {[mhk2.items.siren] = true, [mhk2.items.shield] = true, [mhk2.items.turbo] = true}

-- The game calls this before each new item, and when a hit or a respawn ends the effect.
idlemod.hook(mhk2.symbols.end_powerup, function(original, this)
    local car, item = ffi.cast("mhk2_car *", this), mhk2.used_item
    local more = effects.more[car.number]
    if item and not running[item] then return end
    if not item or car.active_item == item then original(this) end
    for i = 0, 1 do
        if more[i].item ~= NONE and (not item or more[i].item == item) then
            swap(car, more[i])
            original(this)
            swap(car, more[i])
        end
    end
    -- The new effect gets the first place, so the one that is there has to move.
    if item and car.active_item ~= NONE then swap(car, more[0].item == NONE and more[0] or more[1]) end
end)

-- Loading a race makes new karts, and nothing runs for them yet.
idlemod.hook({0x42FCF0, "void (__thiscall *)(void *)", "6A FF 68 22 90 58 00"}, function(original, this)
    local more = effects.more[ffi.cast("mhk2_car *", this).number]
    more[0].item, more[1].item = NONE, NONE
    original(this)
end)

-- A hit only looks at the first place, so a siren or a shield goes there.
local function rank(item) return item == NONE and 0 or item == mhk2.items.turbo and 1 or 2 end
idlemod.on_frame(function()
    for _, car in ipairs(mhk2.cars()) do
        for i = 0, 1 do
            local place = effects.more[car.number][i]
            if rank(place.item) > rank(car.active_item) then swap(car, place) end
        end
    end
end)
