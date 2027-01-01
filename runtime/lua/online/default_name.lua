-- A name for a player who has not chosen one yet.
return function() return ("Chicken %d"):format(math.floor(restomod.time() * 1000) % 9000 + 1000) end
