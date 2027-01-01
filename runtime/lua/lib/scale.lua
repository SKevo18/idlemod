-- Returns a function that multiplies a field of a game object: scale(key, object, field, factor), called in every frame.
-- It keeps the normal value under the key. The game makes new objects for each level or race, and a value that is not
-- from here belongs to such a new object.
return function()
    local seen = {}
    return function(key, object, field, factor)
        local known = seen[key]
        if not known or object[field] ~= known.now then
            known = {normal = object[field]}
            seen[key] = known
        end
        object[field] = known.normal * factor
        known.now = object[field]
    end
end
