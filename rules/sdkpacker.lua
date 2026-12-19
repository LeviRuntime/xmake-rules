rule("sdkpacker")
    on_package(function(target)
        import("modules.sdk_schema", { rootdir = path.directory(os.scriptdir()) })
        import("modules.sdk_headers", { rootdir = path.directory(os.scriptdir()) })

        local options = sdk_schema.configuration(target)
        local selected = sdk_headers.select(target, options)
        assert(#selected > 0, "SDK selection contains no headers")

        -- Dependencies contribute include names, not files to this SDK.
        local includes = {}
        local function collect(entries)
            for _, entry in ipairs(entries) do
                includes[entry.relative] = entry.destination
                includes[entry.source] = entry.destination
            end
        end
        if options.fix_includes then
            for _, dependency in ipairs(target:orderdeps()) do
                if dependency:rule("sdkpacker") or dependency:rule("@xmake-rules/sdkpacker") then
                    collect(sdk_headers.select(dependency, sdk_schema.configuration(dependency)))
                end
            end
            collect(selected)
        end

        local output = assert(not os.islink(options.output) and options.output, "Refusing to write through linked SDK output directory")
        local include_output = assert(not os.islink(options.include_output) and options.include_output, "Refusing to write through linked SDK include directory")
        for _, directory in ipairs(os.dirs(path.join(include_output, "**"))) do
            assert(not os.islink(directory), "Linked SDK header directory: " .. directory)
        end

        -- Stage binary inputs before writing any SDK files.
        local binaries = {}
        if options.binary then
            local library = target:is_shared() and target:artifactfile("implib") or target:targetfile()
            library = assert(library and os.isfile(library) and library, "SDK target library is missing")
            local lib_output = assert(not os.islink(options.lib_output) and options.lib_output, "Refusing to write through linked SDK lib directory")
            binaries[#binaries + 1] = { source = library, destination = path.join(lib_output, path.filename(library)) }
        end
        if options.artifacts then
            local bin_output = assert(not os.islink(options.bin_output) and options.bin_output, "Refusing to write through linked SDK bin directory")
            if target:is_shared() then
                local binary = target:targetfile()
                binary = assert(binary and os.isfile(binary) and binary, "SDK target DLL is missing")
                binaries[#binaries + 1] = { source = binary, destination = path.join(bin_output, path.filename(binary)) }
            end
            local symbol = target:symbolfile()
            if symbol and os.isfile(symbol) then
                binaries[#binaries + 1] = { source = symbol, destination = path.join(bin_output, path.filename(symbol)) }
            end
        end

        os.mkdir(output)
        for _, entry in ipairs(selected) do
            local content = io.readfile(entry.source)
            if options.fix_includes then content = sdk_headers.rewrite(content, entry, includes) end
            local destination = path.join(include_output, entry.destination)
            os.mkdir(path.directory(destination))
            if not os.isfile(destination) or io.readfile(destination) ~= content then io.writefile(destination, content) end
        end
        for _, entry in ipairs(binaries) do
            os.mkdir(path.directory(entry.destination))
            os.cp(entry.source, entry.destination, { copy_if_different = true })
        end
        print("package(%s): %s generated (%d headers)", target:name(), output, #selected)
    end)
