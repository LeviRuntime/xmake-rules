-- A bundle uses one context-wide syntax graph. Keep independently scanned
-- dependencies in their own bundle so consumer edits cannot invalidate it.
function generations(arguments, options)
    if not options.separate_dependencies then
        return { { name = options.name, workdir = options.workdir, arguments = arguments } }
    end
    local function contains(directory, file)
        directory = path.absolute(directory):gsub("\\", "/"):gsub("/+$", "")
        file = path.absolute(file):gsub("\\", "/"):gsub("/+$", "")
        if is_host("windows") then
            directory, file = directory:lower(), file:lower()
        end
        return file == directory or file:startswith(directory .. "/")
    end
    local roots, owners, scans = {}, {}, {}
    for index = 2, #arguments, 2 do
        if arguments[index] == "--root" then roots[#roots + 1] = arguments[index + 1] end
        if arguments[index] == "--package" then
            local name, directory = arguments[index + 1]:match("^([^=]+)=(.+)$")
            owners[#owners + 1] = { name = name, root = directory }
        end
    end
    local function own_scan(scan)
        local selected, length
        -- Match the generator's most-specific owner rule, including dependency
        -- roots nested under a broad project root.
        for _, owner in ipairs(owners) do
            if contains(owner.root, scan) and (not length or #owner.root > length) then
                selected, length = owner.name, #owner.root
            end
        end
        for _, root in ipairs(roots) do
            if contains(scan, root) then return true end
            if contains(root, scan) and (not length or #root > length) then
                selected, length = options.name, #root
            end
        end
        return selected == options.name
    end
    for index = 2, #arguments, 2 do
        if arguments[index] == "--scan" and not own_scan(arguments[index + 1]) then
            scans[#scans + 1] = arguments[index + 1]
        end
    end
    if #scans == 0 then return { { name = options.name, workdir = options.workdir, arguments = arguments } } end

    local dependencyName = options.name .. ".Dependencies"
    local dependencyWork = path.join(options.workdir, "dependencies")
    local dependency = { "bundle", "--root", scans[1] }
    local consumer = { "bundle" }
    local ownerFlags = {
        ["--package"] = true,
        ["--package-link"] = true,
        ["--package-library"] = true,
        ["--package-link-file"] = true,
        ["--package-dependency"] = true,
    }
    for index = 2, #arguments, 2 do
        local flag, value = arguments[index], arguments[index + 1]
        if flag == "--name" then
            table.join2(dependency, { flag, dependencyName })
            table.join2(consumer, { flag, value })
        elseif flag == "--workdir" then
            table.join2(dependency, { flag, dependencyWork })
            table.join2(consumer, { flag, value })
        elseif flag == "--split-system" then
            table.join2(dependency, { flag, value })
            table.join2(consumer, { flag, "false" })
        elseif flag == "--scan" then
            table.join2(own_scan(value) and consumer or dependency, { flag, value })
        elseif
            flag == "--root"
            or flag == "--header"
            or flag == "--link"
            or flag == "--library"
            or flag == "--link-file"
        then
            table.join2(consumer, { flag, value })
        elseif ownerFlags[flag] then
            local name = value:match("^([^=]+)=")
            assert(name ~= dependencyName, "Reserved metadata dependency bundle name: " .. dependencyName)
            table.join2(name == options.name and consumer or dependency, { flag, value })
        else
            table.join2(dependency, { flag, value })
            table.join2(consumer, { flag, value })
        end
    end
    table.join2(consumer, { "--dependency", path.join(options.output, dependencyName .. ".bin") })
    return {
        { name = dependencyName, workdir = dependencyWork, arguments = dependency },
        { name = options.name, workdir = options.workdir, arguments = consumer },
    }
end
