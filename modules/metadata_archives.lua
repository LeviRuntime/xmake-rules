import("core.base.json")

-- A dependency can be linked without appearing in any of the public headers.
function installs(target, directories, selected, full)
    local packages, order, linked = {}, {}, {}
    for _, package in ipairs(target:orderpkgs()) do table.insert(directories, path.absolute(package:installdir())) end
    if not target:is_static() then
        for _, flag in ipairs(target:linkflags()) do
            local value = flag:lower()
            if value:endswith(".lib") or value:endswith(".a") then linked[path.filename(value)] = true end
        end
    end
    for _, directory in ipairs(directories) do
        while not os.isfile(path.join(directory, "manifest.txt")) do
            local parent = path.directory(directory)
            if not parent or parent == directory or parent == "" then break end
            directory = parent
        end
        local file = path.join(directory, "manifest.txt")
        if os.isfile(file) and os.isdir(path.join(directory, "include")) then
            local manifest = io.load(file)
            local existing = packages[manifest.name]
            if existing then
                assert(existing.directory:lower() == directory:lower(), "Conflicting metadata installs: " .. manifest.name)
            else
                local package = {
                    name = manifest.name, directory = directory, dependencies = manifest.librarydeps or {},
                    links = manifest.vars and manifest.vars.links, files = {}, libraries = {}
                }
                packages[package.name] = package
                order[#order + 1] = package
            end
        end
    end
    local needed = {}
    local function include(package)
        if needed[package.name] then return end
        needed[package.name] = true
        for _, dependency in ipairs(package.dependencies) do
            if packages[dependency] then include(packages[dependency]) end
        end
    end
    for _, package in ipairs(order) do
        if full or selected[package.directory] then include(package) end
    end
    local result = {}
    for _, package in ipairs(order) do
        if needed[package.name] then
            local directory = package.directory
            local files = table.join(os.files(path.join(directory, "lib/*.lib")), os.files(path.join(directory, "lib/*.a")))
            table.sort(files)
            local declared, seen = {}, {}
            for _, link in ipairs(table.wrap(package.links)) do declared[path.basename(link):lower()] = true end
            for _, file in ipairs(files) do
                local used = linked[path.filename(file):lower()]
                if target:is_static() then used = not package.links or declared[path.basename(file):lower()] end
                if used then
                    local digest = hash.sha256(file)
                    if not seen[digest] then package.files[#package.files + 1] = file end
                    seen[digest] = true
                end
            end
            for _, file in ipairs(os.files(path.join(directory, "bin/*.dll"))) do
                package.libraries[#package.libraries + 1] = path.filename(file)
            end
            table.sort(package.libraries)
            if full or selected[directory] or #package.files > 0 then result[#result + 1] = package end
        end
    end
    return result
end

-- Publish only the root archive's dependency closure. Do not sweep the output
-- directory: it may also contain another target's generated SDK packages.
function publish(generator, name, output, destination, dependencies, opt)
    opt = opt or { include_dependencies = true }
    local summaries, inputs = {}, {}
    local function summary(file)
        if not summaries[file] then summaries[file] = json.decode(os.iorunv(generator, {"summary", "--input", file})) end
        return summaries[file]
    end
    local function register(file)
        local manifest = summary(file).mManifest
        if inputs[manifest.mName] then return end
        inputs[manifest.mName] = file
        for _, dependency in ipairs(manifest.mDependencies) do
            assert(dependency.mName:match("^[%w_.%-]+$") and dependency.mName ~= "." and dependency.mName ~= "..",
                "Invalid metadata dependency name")
            register(path.join(path.directory(file), dependency.mName .. ".bin"))
        end
    end
    for _, file in ipairs(dependencies or {}) do register(file) end
    local copied, pending = {}, {{ name = name, directory = output }}
    local index = 1
    local archives = {}
    while index <= #pending do
        local current = pending[index]
        index = index + 1
        local package = current.name
        assert(package:match("^[%w_.%-]+$") and package ~= "." and package ~= "..", "Invalid metadata package name")
        if not copied[package] then
            local archive = inputs[package] or path.join(current.directory, package .. ".bin")
            archive = assert(os.isfile(archive) and archive, "Missing metadata dependency: " .. package)
            local metadata = summary(archive)
            assert(metadata.mManifest.mName == package, "Metadata archive name mismatch: " .. archive)
            copied[package] = true
            if package == name or opt.include_dependencies or not inputs[package] then archives[#archives + 1] = archive end
            for _, dependency in ipairs(metadata.mManifest.mDependencies) do
                pending[#pending + 1] = { name = dependency.mName, directory = path.directory(archive) }
            end
        end
    end
    assert(not os.islink(destination), "Refusing to publish metadata through a linked directory")
    os.mkdir(destination)
    for _, archive in ipairs(archives) do
        local manifest = summary(archive).mManifest
        local name = manifest.mName
        local file = path.join(destination, name .. ".bin")
        for _, library in ipairs(manifest.mStaticLibraries) do
            assert(not library:find("[/\\:%z]") and (library:lower():match("^.+%.lib$") or library:lower():match("^.+%.a$")),
                "Invalid static library name: " .. library)
            local source
            if inputs[name] then
                source = path.join(path.directory(path.directory(archive)), "lib", name, library)
            else
                source = opt.linkfiles and opt.linkfiles[name] and opt.linkfiles[name][library:lower()]
            end
            assert(source and os.isfile(source), "Missing metadata static library: " .. name .. "/" .. library)
            local root = path.join(path.directory(destination), "lib")
            local directory = path.join(root, name)
            local output = path.join(directory, library)
            assert(not os.islink(root) and not os.islink(directory) and not os.islink(output),
                "Refusing to publish through a linked library path: " .. output)
            os.mkdir(directory)
            if path.absolute(source) ~= path.absolute(output) then os.cp(source, output, { copy_if_different = true }) end
        end
        if path.absolute(archive) ~= path.absolute(file) then os.cp(archive, file, { copy_if_different = true }) end
    end
    return archives
end
