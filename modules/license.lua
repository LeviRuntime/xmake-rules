-- Inspect project license notices only; never embed the full license in VERSIONINFO.
import("license_catalog")

function read(project, filename)
    if filename == false then return {} end
    local files = {}
    if filename then
        assert(os.isfile(filename), "Missing modpacker.rc.license_file: " .. filename)
        files[1] = filename
    else
        local entries = {}
        for _, entry in ipairs(os.files(path.join(project, "*"))) do
            entries[path.filename(entry):lower()] = entry
        end
        for _, name in ipairs({ "license", "licence", "copying", "notice" }) do
            for _, suffix in ipairs({ "", ".txt", ".md", ".rst" }) do
                local entry = entries[name .. suffix]
                if entry then files[#files + 1] = entry end
            end
        end
    end
    local result, copyrights, seen = {}, {}, {}
    for _, file in ipairs(files) do
        local text = assert(io.readfile(file), "Cannot read license file: " .. file)
        if not result.license then result.license = _identify(text) end
        local licenseDocument = text:lower():gsub("%s+", " "):find("verbatim copies of this license document", 1, true)
        for line in text:gmatch("[^\r\n]+") do
            local notice = line:match("SPDX%-FileCopyrightText:%s*(.+)")
            if not notice and not licenseDocument then
                notice = line:trim():gsub("^[#*/;%-]+%s*", "")
                if not notice:lower():match("^copyright%s+[%(%d]") and not notice:match("^Copyright%s+©") then
                    notice = nil
                end
            end
            -- Apache/GPL appendices include example notices, not project ownership.
            if notice and notice:find("%d%d%d%d") and not notice:find("[%[<>%]]") and not seen[notice] then
                seen[notice] = true
                copyrights[#copyrights + 1] = notice
            end
        end
    end
    if #copyrights > 0 then result.copyright = table.concat(copyrights, "\n") end
    return result
end

function _identify(text)
    local spdx = text:match("SPDX%-License%-Identifier:%s*([^\r\n]+)")
    if spdx then return spdx:gsub("%s*%*/%s*$", ""):trim() end
    local normalized = text:lower():gsub("%s+", " ")
    local function matches(value, terms)
        for _, term in ipairs(terms) do
            if not value:find(term, 1, true) then return false end
        end
        return true
    end
    local heading = normalized:sub(1, 1024)
    local found, position
    for _, entry in ipairs(license_catalog.headings()) do
        local start = heading:find(entry[2][1], 1, true)
        if start and (not position or start < position) and matches(heading, entry[2]) then
            found, position = entry[1], start
        end
    end
    if found then return found end
    for _, entry in ipairs(license_catalog.bodies()) do
        if matches(normalized, entry[2]) then return entry[1] end
    end
end
