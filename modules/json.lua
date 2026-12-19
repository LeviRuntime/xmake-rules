import("core.base.json")

-- Object paths use dots; [] addresses each element of an array.
function ordered_encode(value, rules, indent)
    rules = rules or {}
    indent = indent or 4
    assert(type(rules) == "table", "JSON ordering rules must be a table")
    assert(type(indent) == "number" and indent >= 0 and indent % 1 == 0, "Invalid JSON indentation")
    for key, order in pairs(rules) do
        assert(type(key) == "string" and type(order) == "table", "Invalid JSON ordering rule")
        local seen = {}
        for index, field in pairs(order) do
            assert(
                type(index) == "number" and index >= 1 and index % 1 == 0 and index <= #order and type(field) == "string" and not seen[field],
                "JSON field order must be a list of unique strings"
            )
            seen[field] = true
        end
    end
    local active = {}
    local encode
    encode = function(current, level, currentPath)
        if current == nil or current == json.null or current == json.purenull then return "null" end
        if type(current) ~= "table" then
            return json.encode(current, {pure = true}):gsub("\\/", "/")
        end
        assert(not active[current], "Circular table in mod manifest at " .. currentPath)
        active[current] = true
        local count, maximum, sequence = 0, 0, true
        for key in pairs(current) do
            count = count + 1
            if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
                sequence = false
            elseif key > maximum then
                maximum = key
            end
        end
        sequence = sequence and count == maximum
        local markedArray = json.is_marked_as_array(current)
        assert(not markedArray or sequence, "Invalid JSON array at " .. currentPath)
        local array = markedArray or (sequence and count > 0)
        local parts = {}
        local padding = string.rep(" ", (level + 1) * indent)
        if array then
            for _, item in ipairs(current) do
                parts[#parts + 1] = padding .. encode(item, level + 1, currentPath .. "[]")
            end
        else
            local order, seen = {}, {}
            for _, key in ipairs(rules[currentPath] or {}) do
                if current[key] ~= nil then order[#order + 1] = key; seen[key] = true end
            end
            for key in table.orderpairs(current) do
                assert(type(key) == "string", "JSON object keys must be strings at " .. currentPath)
                if not seen[key] then order[#order + 1] = key end
            end
            for _, key in ipairs(order) do
                local childPath = currentPath == "" and key or currentPath .. "." .. key
                parts[#parts + 1] = padding .. json.encode(key, {pure = true}) .. ": "
                    .. encode(current[key], level + 1, childPath)
            end
        end
        active[current] = nil
        local open, close = array and "[" or "{", array and "]" or "}"
        if #parts == 0 then return open .. close end
        return open .. "\n" .. table.concat(parts, ",\n") .. "\n" .. string.rep(" ", level * indent) .. close
    end
    return encode(value, 0, "")
end
