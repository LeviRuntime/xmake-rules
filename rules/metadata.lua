rule("metadata")
    after_build(function(target, opt)
        import("core.tool.compiler")
        import("async.runjobs")
        import("utils.progress")
        import("utils.waiting_indicator")
        import("core.base.tty")
        import("lib.detect.find_file")
        import("modules.options", { rootdir = path.directory(os.scriptdir()), alias = "package_options" })
        import("modules.metadata_schema", { rootdir = path.directory(os.scriptdir()) })
        import("modules.sdk_schema", { rootdir = path.directory(os.scriptdir()) })
        import("modules.sdk_headers", { rootdir = path.directory(os.scriptdir()) })
        import("modules.compile_context", { rootdir = path.directory(os.scriptdir()) })
        import("modules.metadata_archives", { rootdir = path.directory(os.scriptdir()) })
        import("modules.metadata_plan", { rootdir = path.directory(os.scriptdir()) })

        local function link_inputs(owner)
            if owner:is_shared() then
                return { path.filename(owner:artifactfile("implib")) }, { path.filename(owner:targetfile()) }
            elseif owner:is_static() then
                return {}, {}, { owner:targetfile() }
            end
            return {}, {}
        end

        local options = target:extraconf("rules", "@xmake-rules/metadata")
            or target:extraconf("rules", "metadata")
            or {}
        options = package_options.resolve(options, target, {
            generator = "LeviNativeGenerate",
            name = target:name(),
            output = "@(projectdir)/bin/@(target:name)/metadata",
            workdir = "@(builddir)/metadata/@(target:name)",
            destination = "@(output)",
        }, {
            output = "projectdir",
            workdir = "projectdir",
            destination = "projectdir",
            source = "projectdir",
            ["roots[]"] = "projectdir",
            ["headers[]"] = "projectdir",
            ["scans[]"] = "projectdir",
            ["owners[].root"] = "projectdir",
            ["owners[].linkfiles[]"] = "projectdir",
            ["dependencies[]"] = "projectdir",
        })
        options = metadata_schema.options(options)
        assert(
            options.full or (#options.scans == 0 and #options.owners == 0),
            "metadata.scans and owners require full = true"
        )
        local selected_packages, selected_targets = {}, {}
        for _, selector in ipairs(options.exports) do
            local kind, name = selector:match("^(%w+):(.+)$")
            if kind == "package" then
                local package = assert(target:pkg(name), "Metadata export package is not attached to target: " .. name)
                selected_packages[path.absolute(package:installdir())] = true
            elseif kind == "target" then
                local dependency = assert(target:dep(name), "Metadata export target is not a dependency: " .. name)
                selected_targets[dependency:fullname()] = true
            else
                raise("metadata.exports expects package:<alias> or target:<name>: " .. selector)
            end
        end
        local generator = options.generator
        if os.isfile(generator) then
            generator = path.absolute(generator)
        else
            local environment = os.joinenvs(target:pkgenvs(), os.getenvs())
            local searchpaths = path.splitenv(environment.PATH or environment.Path or environment.path or "")
            if is_host("windows") and not generator:lower():endswith(".exe") then generator = generator .. ".exe" end
            generator = assert(
                find_file(generator, searchpaths),
                "Cannot find LeviNativeGenerate; add the levinativegen package or configure metadata.generator"
            )
        end

        local source = compile_context.source(target, options.source)
        assert(not os.islink(options.output), "Refusing to generate metadata through a linked directory")
        os.mkdir(options.workdir)
        local database, flags = compile_context.command(target, source, options.workdir)
        local arguments = {
            "bundle",
            "--name",
            options.name,
            "--output",
            options.output,
            "--workdir",
            options.workdir,
            "--progress",
            "true",
            "--split-system",
            tostring(options.full),
            "--compdb",
            database,
            "--incremental",
            tostring(options.incremental),
        }
        local owners, names, includedirs = {}, {}, {}
        local linkfiles = {}
        local function add_link_file(name, file)
            file = path.absolute(file)
            local files = linkfiles[name] or {}
            linkfiles[name] = files
            local key = path.filename(file):lower()
            if files[key] then
                assert(files[key] == file, "Conflicting link files for " .. name .. ": " .. file)
                return
            end
            files[key] = file
            if name == options.name then
                table.join2(arguments, { "--link-file", file })
            else
                table.join2(arguments, { "--package-link-file", name .. "=" .. file })
            end
        end
        local function add_owner(name, root, links, libraries, files)
            -- Preserve explicit owner spelling when installed package names differ only in case.
            name = names[name:lower()] or name
            names[name:lower()] = name
            root = path.absolute(root)
            local key = root:gsub("\\", "/"):lower()
            if owners[key] then
                assert(owners[key] == name, "Conflicting metadata owners for " .. root)
                return
            end
            if not os.isdir(root) then return end
            owners[key] = name
            table.join2(arguments, { "--package", name .. "=" .. root })
            for _, file in ipairs(files or {}) do
                add_link_file(name, file)
            end
            for _, link in ipairs(links or {}) do
                table.join2(arguments, { "--package-link", name .. "=" .. link })
            end
            for _, library in ipairs(libraries or {}) do
                table.join2(arguments, { "--package-library", name .. "=" .. library })
            end
        end
        local function stage(owner)
            local rule = owner:rule("@xmake-rules/sdkpacker") or owner:rule("sdkpacker")
            if not rule then return nil end
            rule:script("package")(owner)
            local settings = sdk_schema.configuration(owner)
            includedirs[#includedirs + 1] = settings.include_output
            return settings
        end
        for _, owner in ipairs(options.owners) do
            add_owner(owner.name, owner.root, owner.links, owner.libraries, owner.linkfiles)
        end
        local static_targets = {}
        for _, dependency in ipairs(target:orderdeps({ inherit = true })) do
            local settings = stage(dependency)
            local selected = selected_targets[dependency:fullname()]
            assert(not selected or settings, "Metadata export target needs sdkpacker: " .. dependency:fullname())
            if settings and (options.full or selected) then
                add_owner(dependency:name(), settings.include_output, link_inputs(dependency))
                if dependency:is_static() then static_targets[#static_targets + 1] = dependency end
                if selected then table.join2(arguments, { "--scan", settings.include_output }) end
            end
        end
        local settings = stage(target)
        local roots, headers = table.copy(options.roots), table.copy(options.headers)
        if settings then
            if #roots == 0 then roots = { settings.include_output } end
            if #headers == 0 then
                for _, entry in ipairs(sdk_headers.select(target, settings)) do
                    headers[#headers + 1] = path.join(settings.include_output, entry.destination)
                end
            end
        end
        assert(#roots > 0 and #headers > 0, "Metadata export needs sdkpacker, or explicit roots and headers")
        for _, root in ipairs(roots) do
            table.join2(arguments, { "--root", root })
        end
        for _, header in ipairs(headers) do
            table.join2(arguments, { "--header", header })
        end
        for _, scan in ipairs(options.scans) do
            table.join2(arguments, { "--scan", scan })
        end

        local installs =
            metadata_archives.installs(target, compile_context.include_paths(flags), selected_packages, options.full)
        for _, package in ipairs(installs) do
            local root = path.join(package.directory, "include")
            add_owner(package.name, root, {}, package.libraries, package.files)
            if selected_packages[package.directory] then table.join2(arguments, { "--scan", root }) end
        end
        local function link_dependency(name, dependency)
            local other = names[dependency:lower()]
            if other and linkfiles[other] then
                table.join2(arguments, { "--package-dependency", names[name:lower()] .. "=" .. other })
            end
        end
        for _, package in ipairs(installs) do
            for _, dependency in ipairs(package.dependencies) do
                link_dependency(package.name, dependency)
            end
        end
        for _, owner in ipairs(static_targets) do
            for _, package in ipairs(owner:orderpkgs()) do
                link_dependency(owner:name(), package:name())
            end
            for _, dependency in ipairs(owner:orderdeps({ inherit = true })) do
                link_dependency(owner:name(), dependency:name())
            end
        end
        local program = compiler.load("cxx", { target = target }):program()
        local cl = table.contains({ "cl", "clang-cl" }, path.basename(program):lower())
        for _, directory in ipairs(includedirs) do
            table.join2(arguments, { "--flag", (cl and "/I" or "-I") .. directory })
        end
        for _, flag in ipairs(options.flags) do
            table.join2(arguments, { "--flag", flag })
        end
        for _, dependency in ipairs(options.dependencies) do
            table.join2(arguments, { "--dependency", dependency })
        end
        local links, libraries, files = link_inputs(target)
        for _, file in ipairs(files or {}) do
            add_link_file(options.name, file)
        end
        for _, link in ipairs(links) do
            table.join2(arguments, { "--link", link })
        end
        for _, library in ipairs(libraries) do
            table.join2(arguments, { "--library", library })
        end
        local environment = os.joinenvs(compiler.load("cxx", { target = target }):runenvs(), target:pkgenvs())
        if options.reproducible then environment.SOURCE_DATE_EPOCH = os.getenv("SOURCE_DATE_EPOCH") or "0" end
        local generationName = options.name
        local function report(percent, message)
            local bar = ""
            if not io.isatty() or os.getwinsize().width >= 100 then
                local filled = math.floor(percent / 5)
                bar = "[" .. ("="):rep(filled) .. (" "):rep(20 - filled) .. "] "
            end
            progress.show(opt.progress:percent(), "metadata(%s) %s%3d%% %s", generationName, bar, percent, message)
        end

        local function generate(generation)
            generationName = generation.name
            os.mkdir(generation.workdir)
            local logfile = path.join(generation.workdir, "generate.log")
            local diagnostics = path.join(generation.workdir, "diagnostics.log")
            io.writefile(logfile, "")
            local offset, completion = 0, nil
            local function read_progress()
                if os.filesize(logfile) <= offset then return end
                local file = io.open(logfile, "rb")
                file:seek("set", offset)
                local chunk = file:read("*all") or ""
                file:close()

                -- A poll may see several archives or only part of a line.
                for line in chunk:gmatch("([^\n]*)\n") do
                    offset = offset + #line + 1
                    local done, count, message = line:match("^SDK_PROGRESS (%d+) (%d+) ([^\r]+)")
                    local current, total = tonumber(done), tonumber(count)
                    if total and current < total then
                        report(math.floor(current * 100 / total), message)
                    elseif total and total > 0 and current == total then
                        completion = message
                    end
                end
            end

            -- One timer owns the spinner and progress lines. runjobs' own indicator
            -- would leave its process name on the line whenever the stage changes.
            local spinner = io.isatty() and tty.has_vtansi() and waiting_indicator.new()
            local status, errors
            runjobs("metadata/" .. target:fullname(), function()
                status, errors = os.execv(generator, generation.arguments, {
                    setenvs = environment,
                    stdout = logfile,
                    stderr = diagnostics,
                    try = true,
                })
            end, {
                on_timer = function()
                    if spinner then spinner:clear() end
                    read_progress()
                    if spinner then spinner:write() end
                end,
                on_exit = function()
                    if spinner then spinner:stop() end
                end,
            })
            read_progress()
            assert(
                status == 0,
                "Metadata generation failed; diagnostics: "
                    .. diagnostics
                    .. "\n"
                    .. (io.readfile(diagnostics) or errors or "Cannot start LeviNativeGenerate")
            )
            if os.filesize(diagnostics) > 0 then
                progress.show_output("metadata diagnostics: %s", path.relative(diagnostics, os.projectdir()))
            end
            if generation.name ~= options.name then report(100, completion or "Generated") end
            return completion
        end

        local completion
        for _, generation in ipairs(metadata_plan.generations(arguments, options)) do
            completion = generate(generation)
        end
        local archives = metadata_archives.publish(
            generator,
            options.name,
            options.output,
            options.destination,
            options.dependencies,
            { include_dependencies = options.full, linkfiles = linkfiles }
        )
        report(100, string.format("%s, %d archives", completion or "Generated", #archives))
        progress.show_output("metadata output: %s", path.relative(options.destination, os.projectdir()))
    end)
