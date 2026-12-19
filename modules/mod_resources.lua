import("core.base.semver")
import("license", { alias = "project_license" })
import("repository")

function _version(value, field)
    local major, minor, patch, revision = value:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    local prerelease = false
    if not major then
        local version = semver.new(value)
        assert(version, "Invalid modpacker.rc." .. field .. ": " .. value)
        major, minor, patch, revision = version:major(), version:minor(), version:patch(), 0
        prerelease = #version:prerelease() > 0
    end
    local parts = { tonumber(major), tonumber(minor), tonumber(patch), tonumber(revision) }
    for _, part in ipairs(parts) do
        assert(
            part >= 0 and part <= 65535 and part % 1 == 0,
            "modpacker.rc." .. field .. " components must be integers in 0..65535: " .. value
        )
    end
    return table.concat(parts, ","), prerelease
end

function _quote(value)
    assert(not value:find("[%z\1-\8\11\12\14-\31]"), "Unsupported control character in modpacker.rc string")
    value = value:gsub("\\", "\\\\"):gsub('"', '""'):gsub("\r", "\\r"):gsub("\n", "\\n"):gsub("\t", "\\t")
    return '"' .. value .. '\\0"'
end

function generate(target, settings, manifest)
    if settings == true then settings = {} end
    local notices = {}
    local license = settings.license
    if license == nil then license = target:license() end
    if (license == nil and settings.comments == nil) or settings.copyright == nil or settings.copyright == true then
        notices = project_license.read(os.projectdir(), settings.license_file)
    end
    if license == nil then license = notices.license end
    if license == nil then license = "" end
    local copyright = settings.copyright
    if copyright == nil or copyright == true then
        copyright = notices.copyright
        if copyright == nil and settings.copyright == true then
            assert(
                type(manifest.author) == "string" and manifest.author:trim() ~= "",
                "modpacker.rc.copyright = true requires manifest.author or repository_info; alternatively set an explicit copyright string"
            )
            local years, reason = repository.years(os.projectdir())
            assert(
                years,
                "Cannot generate modpacker.rc.copyright: "
                    .. (reason or "Unknown Git history")
                    .. "; alternatively set an explicit copyright string"
            )
            copyright = string.format("Copyright (C) %s %s", years, manifest.author)
        end
        if copyright == nil then copyright = "" end
    end
    local function field(name, default)
        local value = settings[name]
        if value == nil then return default end
        return value
    end
    local defaultVersion = manifest.version or target:version() or "0.0.0"
    local fileVersion = field("file_version", defaultVersion)
    local productVersion = field("product_version", fileVersion or defaultVersion)
    local fileNumbers, productNumbers, prerelease
    if fileVersion then
        fileNumbers, prerelease = _version(fileVersion, "file_version")
    end
    if productVersion then productNumbers = _version(productVersion, "product_version") end
    local flags = (is_mode("debug") and 1 or 0) + (prerelease and 2 or 0)
    local strings = {
        { "CompanyName", field("company_name", manifest.author or "") },
        { "FileDescription", field("file_description", manifest.description or manifest.name) },
        { "FileVersion", fileVersion },
        { "InternalName", field("internal_name", target:basename()) },
        { "LegalCopyright", copyright },
        { "LegalTrademarks", field("trademarks", "") },
        { "OriginalFilename", field("original_filename", path.filename(target:targetfile())) },
        { "ProductName", field("product_name", manifest.name) },
        { "ProductVersion", productVersion },
        { "Comments", field("comments", license) },
    }
    local lines = {
        "#pragma code_page(65001)",
        "LANGUAGE 0, 0",
        "1 VERSIONINFO",
    }
    if fileNumbers then lines[#lines + 1] = "FILEVERSION " .. fileNumbers end
    if productNumbers then lines[#lines + 1] = "PRODUCTVERSION " .. productNumbers end
    table.join2(lines, {
        "FILEFLAGSMASK 0x3fL",
        "FILEFLAGS " .. flags,
        "FILEOS 0x40004L",
        "FILETYPE " .. (target:is_shared() and "0x2L" or "0x1L"),
        "FILESUBTYPE 0x0L",
        "BEGIN",
        '    BLOCK "StringFileInfo"',
        "    BEGIN",
        '        BLOCK "000004B0"',
        "        BEGIN",
    })
    for _, entry in ipairs(strings) do
        if entry[2] ~= false then
            lines[#lines + 1] = '            VALUE "' .. entry[1] .. '", ' .. _quote(entry[2])
        end
    end
    table.join2(lines, {
        "        END",
        "    END",
        '    BLOCK "VarFileInfo"',
        "    BEGIN",
        '        VALUE "Translation", 0, 1200',
        "    END",
        "END",
        "",
    })
    local source = path.join(target:autogendir(), "rules", "modpacker", "version.rc")
    local content = table.concat(lines, "\n")
    -- Preserve the timestamp so unchanged metadata does not recompile/relink.
    if not os.isfile(source) or io.readfile(source) ~= content then
        os.mkdir(path.directory(source))
        io.writefile(source, content)
        -- Xmake's timestamp checks can otherwise miss two metadata updates in
        -- the same clock tick, even after rc.exe has produced a new resource.
        os.tryrm(target:dependfile(target:objectfile(source)))
        os.tryrm(target:dependfile())
    end
    return source
end
