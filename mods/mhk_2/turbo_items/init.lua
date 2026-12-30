local mhk2 = idlemod.game

mhk2.on_powerup(function(car, item)
    idlemod.log("kart %d: %s becomes turbo", car.number, mhk2.item_names[item])
    return mhk2.items.turbo
end)
