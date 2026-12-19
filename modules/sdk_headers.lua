import("regex")

function _normalize(value)
    return value:gsub("\\", "/")
end

function _glob(pattern)
    local parts, index = {"^"}, 1
    while index <= #pattern do
        local char = pattern:sub(index, index)
        if char == "*" and pattern:sub(index + 1, index + 1) == "*" then
            parts[#parts + 1] = ".*"
            index = index + (pattern:sub(index + 2, index + 2) == "/" and 3 or 2)
        elseif char == "*" then
            parts[#parts + 1] = "[^/]*"
            index = index + 1
        elseif char == "?" then
            parts[#parts + 1] = "[^/]"
            index = index + 1
        else
            parts[#parts + 1] = char:gsub("([%%%^%$%(%)%.%[%]%+%-%?])", "%%%1")
            index = index + 1
        end
    end
    parts[#parts + 1] = "$"
    return table.concat(parts)
end

function _installed_name(relative, suffixes)
    for _, suffix in ipairs(suffixes) do
        if relative:sub(-#suffix) == suffix then return relative:sub(1, -#suffix - 1) .. ".h" end
    end
    return relative
end

function select(owner, options)
    local patterns = {}
    for _, pattern in ipairs(options.patterns) do
        if options.match == "regex" then patterns[#patterns + 1] = regex.compile(pattern)
        elseif options.match == "glob" then patterns[#patterns + 1] = _glob(_normalize(pattern))
        else patterns[#patterns + 1] = _normalize(pattern) end
    end
    local selected, names = {}, {}
    for _, header in ipairs(owner:headerfiles()) do
        local relative = _normalize(path.relative(path.absolute(header), options.root))
        relative = assert(relative ~= ".." and not relative:startswith("../") and relative, "SDK header is outside root: " .. header)
        local hit = false
        for _, pattern in ipairs(patterns) do
            if options.match == "regex" then hit = regex.search(pattern, relative)
            elseif options.match == "exact" then hit = relative == pattern
            else hit = relative:match(pattern) ~= nil end
            if hit then break end
        end
        if hit == (options.mode == "whitelist") then
            local destination = options.fix_includes and _installed_name(relative, options.strip_suffixes) or relative
            destination = assert(not names[destination:lower()] and destination, "Duplicate SDK header path: " .. destination)
            names[destination:lower()] = true
            selected[#selected + 1] = { source = _normalize(path.join(options.root, relative)), relative = relative, destination = destination }
        end
    end
    return selected
end

function rewrite(content, entry, includes)
    return content:gsub("([^\r\n]+)", function(line)
        local prefix, reference, suffix = line:match("^([ \t]*#[ \t]*include[ \t]*[<\"])([^>\"\r\n]+)([>\"])")
        if not reference then return line end
        local tail = line:sub(#prefix + #reference + #suffix + 1)
        local replacement
        if suffix == '"' then
            replacement = includes[_normalize(path.absolute(reference, path.directory(entry.source)))]
        end
        replacement = replacement or includes[_normalize(reference)]
        if not replacement then return line end
        if not reference:find("[/\\]") and path.directory(replacement) == path.directory(entry.destination) then
            replacement = path.filename(replacement)
        end
        return prefix .. replacement .. suffix .. tail
    end)
end
