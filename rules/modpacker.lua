rule("modpacker")
    on_config("windows", "mingw", function(target)
        local settings = target:extraconf("rules", "@xmake-rules/modpacker")
            or target:extraconf("rules", "modpacker")
            or {}
        if settings.rc == nil then return end
        import("modules.mod_schema", { rootdir = path.directory(os.scriptdir()) })
        import("modules.mod_resources", { rootdir = path.directory(os.scriptdir()) })

        local options = mod_schema.configuration(target)
        if options.rc == false then return end
        assert(target:is_binary() or target:is_shared(), "modpacker.rc requires an executable or shared library")
        local manifest = mod_schema.resolve_manifest(target, options)
        local source = mod_resources.generate(target, options.rc, manifest)
        target:add("files", source)
        target:data_set("modpacker.manifest", manifest)
    end)

    after_build(function(target)
        import("modules.mod_schema", { rootdir = path.directory(os.scriptdir()) })
        import("modules.json", { rootdir = path.directory(os.scriptdir()), alias = "ordered_json" })

        local options = mod_schema.configuration(target)
        local output = assert(
            not os.islink(options.output) and options.output,
            "Refusing to write through linked mod output directory"
        )

        local binary = target:targetfile()
        binary = assert(
            (not options.write_manifest or target:is_shared()) and binary and os.isfile(binary) and binary,
            "Manifest packaging requires a built shared library; use write_manifest = false for executables"
        )

        local manifest_json
        if options.write_manifest then
            local manifest = target:data("modpacker.manifest") or mod_schema.resolve_manifest(target, options)

            -- Generate the manifest file
            local orders = {
                [""] = {
                    "entry",
                    "name",
                    "type",
                    "platform",
                    "passive",
                    "version",
                    "author",
                    "description",
                    "extraInfo",
                    "dependencies",
                    "optionalDependencies",
                    "conflicts",
                    "loadBefore",
                },
            }
            for _, field in ipairs({ "dependencies", "optionalDependencies", "conflicts", "loadBefore" }) do
                orders[field .. "[]"] = { "name", "version" }
            end
            for key, order in pairs(options.manifest_order) do
                orders[key] = order
            end
            manifest_json = ordered_json.ordered_encode(manifest, orders, 4) .. "\n"
        end

        -- Additional packaged files
        local staged_assets = {}
        local asset_outputs = { output }
        for _, directory in ipairs(options.asset_outputs) do
            directory = assert(
                not os.islink(directory) and directory,
                "Refusing to write through linked asset output directory"
            )
            asset_outputs[#asset_outputs + 1] = directory
        end
        for _, asset in ipairs(options.assets) do
            local relative = path.relative(asset.destination, output):gsub("\\", "/")
            relative = assert(
                relative ~= ".." and not relative:startswith("../") and relative,
                "Mod asset escapes output directory"
            )
            local source = path.absolute(asset.source, os.projectdir())
            source = assert(os.exists(source) and source, "Missing mod asset: " .. asset.source)
            for _, directory in ipairs(asset_outputs) do
                staged_assets[#staged_assets + 1] = { source = source, destination = path.join(directory, relative) }
            end
        end

        -- Copy package file
        os.mkdir(output)
        os.cp(binary, path.join(output, path.filename(binary)), { copy_if_different = true })
        if options.symbols ~= false then
            local symbol = target:symbolfile()
            if symbol and os.isfile(symbol) then
                local symbol_output = assert(
                    not os.islink(options.symbol_output) and options.symbol_output,
                    "Refusing to write through linked mod symbol directory"
                )
                os.mkdir(symbol_output)
                os.cp(symbol, path.join(symbol_output, path.filename(symbol)), { copy_if_different = true })
            end
        end
        for _, asset in ipairs(staged_assets) do
            if os.isdir(asset.source) then
                for _, source in ipairs(os.files(path.join(asset.source, "**"))) do
                    local relative = path.relative(source, asset.source)
                    local destination = path.join(asset.destination, relative)
                    os.mkdir(path.directory(destination))
                    os.cp(source, destination, { copy_if_different = true })
                end
            else
                os.mkdir(path.directory(asset.destination))
                os.cp(asset.source, asset.destination, { copy_if_different = true })
            end
        end

        if manifest_json then io.writefile(path.join(output, "manifest.json"), manifest_json) end
    end)
