-- Byte-oriented regular expressions for header paths. Matching tracks a set of
-- input positions, so ambiguous alternatives do not cause exponential backtracking.
function compile(pattern)
    local index = 1
    local parseExpression
    local function fail(message)
        error(string.format("Invalid SDK regex %q at byte %d: %s", pattern, index, message))
    end
    local function peek() return pattern:sub(index, index) end
    local function take()
        local value = peek()
        index = index + 1
        return value
    end
    local function literal(value)
        return function(char) return char == value end
    end
    local function escape()
        local char = take()
        if char == "" then fail("trailing escape") end
        local classes = {d = "%d", w = "[%w_]", s = "%s"}
        if classes[char:lower()] then
            local class = classes[char:lower()]
            local negate = char ~= char:lower()
            return function(value) return (value:match(class) ~= nil) ~= negate end
        end
        local controls = {n = "\n", r = "\r", t = "\t", f = "\f", v = "\v"}
        if controls[char] then return literal(controls[char]), controls[char] end
        if char == "x" then
            local hex = pattern:sub(index, index + 1)
            if not hex:match("^%x%x$") then fail("expected two hexadecimal digits") end
            index = index + 2
            local value = string.char(tonumber(hex, 16))
            return literal(value), value
        end
        if char:match("[%w]") then fail("unsupported escape \\" .. char) end
        return literal(char), char
    end
    local function classItem()
        local char = take()
        if char == "" then fail("unterminated character class") end
        if char == "\\" then return escape() end
        return literal(char), char
    end
    local function characterClass()
        local negate = peek() == "^"
        if negate then take() end
        local items = {}
        while peek() ~= "]" or #items == 0 do
            if peek() == "" then fail("unterminated character class") end
            local predicate, first = classItem()
            if peek() == "-" and pattern:sub(index + 1, index + 1) ~= "]" then
                take()
                local _, last = classItem()
                if not first or not last or first:byte() > last:byte() then fail("invalid character range") end
                local lower, upper = first:byte(), last:byte()
                predicate = function(char) return char:byte() >= lower and char:byte() <= upper end
            end
            items[#items + 1] = predicate
        end
        take()
        return {kind = "char", predicate = function(char)
            local hit = false
            for _, predicate in ipairs(items) do
                if predicate(char) then hit = true; break end
            end
            return hit ~= negate
        end}
    end
    local function atom()
        local char = take()
        if char == "(" then
            local kind = "group"
            if peek() == "?" then
                take()
                local modifier = take()
                if modifier == "=" then kind = "ahead"
                elseif modifier == "!" then kind = "notAhead"
                elseif modifier ~= ":" then fail("unsupported group modifier") end
            end
            local child = parseExpression()
            if take() ~= ")" then fail("unterminated group") end
            return {kind = kind, child = child}
        elseif char == "[" then return characterClass()
        elseif char == "\\" then return {kind = "char", predicate = escape()}
        elseif char == "." then return {kind = "char", predicate = function(value) return value ~= "\n" end}
        elseif char == "^" then return {kind = "start"}
        elseif char == "$" then return {kind = "finish"}
        elseif char:match("^[*+?{}]$") then fail("quantifier without an atom") end
        return {kind = "char", predicate = literal(char)}
    end
    local function sequence()
        local children = {}
        while peek() ~= "" and peek() ~= ")" and peek() ~= "|" do
            local node = atom()
            local char = peek()
            local minimum, maximum
            if char == "*" then minimum, maximum = 0, math.huge; take()
            elseif char == "+" then minimum, maximum = 1, math.huge; take()
            elseif char == "?" then minimum, maximum = 0, 1; take()
            elseif char == "{" then
                take()
                local digits = pattern:sub(index):match("^%d+")
                if not digits then fail("expected repetition count") end
                index = index + #digits
                minimum = tonumber(digits)
                maximum = minimum
                if peek() == "," then
                    take()
                    digits = pattern:sub(index):match("^%d+")
                    maximum = digits and tonumber(digits) or math.huge
                    if digits then index = index + #digits end
                end
                if take() ~= "}" or maximum < minimum then fail("invalid repetition bounds") end
            end
            if minimum then
                node = {kind = "repeat", child = node, minimum = minimum, maximum = maximum}
                if peek() == "?" then take() end -- Greediness does not affect boolean selection.
                if peek():match("^[*+?{]$") then fail("repeated quantifier") end
            end
            children[#children + 1] = node
        end
        return {kind = "sequence", children = children}
    end
    parseExpression = function()
        local children = {sequence()}
        while peek() == "|" do take(); children[#children + 1] = sequence() end
        return {kind = "choice", children = children}
    end
    local tree = parseExpression()
    if peek() ~= "" then fail("unexpected closing parenthesis") end
    return tree
end

function search(tree, text)
    local memo = {}
    local evaluate
    local function union(destination, source)
        for position in pairs(source) do destination[position] = true end
    end
    local function equal(left, right)
        for key in pairs(left) do if not right[key] then return false end end
        for key in pairs(right) do if not left[key] then return false end end
        return true
    end
    evaluate = function(node, position)
        memo[node] = memo[node] or {}
        if memo[node][position] then return memo[node][position] end
        local result = {}
        local kind = node.kind
        if kind == "char" then
            if position <= #text and node.predicate(text:sub(position, position)) then result[position + 1] = true end
        elseif kind == "start" then
            if position == 1 then result[position] = true end
        elseif kind == "finish" then
            if position == #text + 1 or (position == #text and text:sub(-1) == "\n") then result[position] = true end
        elseif kind == "group" then
            union(result, evaluate(node.child, position))
        elseif kind == "ahead" or kind == "notAhead" then
            local hit = not table.empty(evaluate(node.child, position))
            if hit == (kind == "ahead") then result[position] = true end
        elseif kind == "choice" then
            for _, child in ipairs(node.children) do union(result, evaluate(child, position)) end
        elseif kind == "sequence" then
            result[position] = true
            for _, child in ipairs(node.children) do
                local following = {}
                for current in pairs(result) do union(following, evaluate(child, current)) end
                result = following
                if table.empty(result) then break end
            end
        elseif kind == "repeat" then
            local frontier = {[position] = true}
            local count = 0
            if node.minimum == 0 then result[position] = true end
            while count < node.maximum and not table.empty(frontier) do
                local following = {}
                for current in pairs(frontier) do union(following, evaluate(node.child, current)) end
                count = count + 1
                if count >= node.minimum then union(result, following) end
                -- Empty matches reach a fixed point; arbitrarily large bounds
                -- must not turn an empty expression into a long-running loop.
                if equal(frontier, following) then
                    if node.maximum >= node.minimum then union(result, following) end
                    break
                end
                frontier = following
            end
        end
        memo[node][position] = result
        return result
    end
    for position = 1, #text + 1 do
        if not table.empty(evaluate(tree, position)) then return true end
    end
    return false
end
