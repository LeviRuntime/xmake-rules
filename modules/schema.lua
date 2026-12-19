import("core.base.json")

-- Keep the upstream module unchanged. It uses Lua metatables and returns its
-- exports, so load it in Lua's normal environment behind this Xmake module.
local libraryTypes = debug.global("dofile")(path.join(os.scriptdir(), "vendor/tableshape/init.lua")).types

local nonempty = libraryTypes.string * libraryTypes.custom(function(value)
    return value ~= "", "expected a nonempty string"
end)

local boolean = libraryTypes.boolean + (
    libraryTypes.string / function(value)
        return value:trim():lower()
    end * libraryTypes.one_of({"true", "false"}) / function(value)
        return value == "true"
    end
)

local object = libraryTypes.table * libraryTypes.custom(function(value)
    if value == json.purenull or json.is_marked_as_array(value) then
        return false, "expected an object"
    end
    for key in pairs(value) do
        if type(key) ~= "string" then return false, "expected string object keys" end
    end
    return true
end)

-- array_of alone walks ipairs and would silently ignore sparse or named keys.
local sequence = libraryTypes.table * libraryTypes.custom(function(value)
    if value == json.purenull then return false, "expected an array, not null" end
    local count = 0
    for key in pairs(value) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #value then
            return false, "expected a dense array without named keys"
        end
        count = count + 1
    end
    return count == #value, "expected a dense array"
end)

function types()
    return libraryTypes, { nonempty = nonempty, boolean = boolean, object = object, sequence = sequence }
end

function normalize(shape, value, label)
    local result, errors = shape:transform(value)
    assert(result, "Invalid " .. label .. ": " .. tostring(errors))
    return result
end
