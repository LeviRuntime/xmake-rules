import("core.project.config")
import("core.base.json")

-- Resolve configuration fields lazily using the same dependency graph.
-- Rules supply defaults and path bases; no option name has special semantics.
function resolve(options, target, defaults, paths)
    local source = table.join(defaults or {}, options)
    local methods = {
        name = true, fullname = true, basename = true, kind = true, version = true,
        plat = true, arch = true, targetfile = true, targetdir = true,
        symbolfile = true, scriptdir = true
    }
    local cache, resolving, tables = {}, {}, {}
    local resolveField, expand
    local providers = {
        target = function(key)
            if methods[key] then return target[key](target) end
            if key == "filename" then return path.filename(target:targetfile()) end
            if key == "mode" then return config.mode() end
        end,
        config = config.get,
        env = os.getenv,
        dependency = function(key)
            local name, field = key:match("^(.+):([^:]+)$")
            local dependency = name and target:dep(name)
            if dependency and methods[field] then return dependency[field](dependency) end
        end,
        package = function(key)
            local name, field = key:match("^(.+):([^:]+)$")
            local package = name and target:pkg(name)
            if not package then return nil end
            if field == "installdir" then return package:installdir() end
            local version = package:get("version")
            if field == "version" then return version end
            if type(version) == "string" then
                local major, minor, patch = version:match("^v?(%d+)%.(%d+)%.(%d+)")
                return ({["version.major"] = major, ["version.minor"] = minor, ["version.patch"] = patch})[field]
            end
        end,
        options = function(key) return resolveField(key) end
    }
    local builtins = {
        projectdir = os.projectdir,
        builddir = function() return config.builddir({ absolute = true }) end,
        mode = config.mode, plat = config.plat, arch = config.arch
    }
    local function variable(name)
        local namespace, key = name:match("^([%w_]+):(.+)$")
        local provider = namespace and providers[namespace] or builtins[name]
        local value
        if provider then value = provider(key)
        elseif not namespace then value = resolveField(name) end
        assert(value ~= nil, "Unknown or unavailable package variable: @(" .. name .. ")")
        assert(
            type(value) == "string" or type(value) == "number" or type(value) == "boolean",
            "Package variable must be scalar: @(" .. name .. ")"
        )
        return tostring(value)
    end
    expand = function(value, location)
        if cache[location] ~= nil then return cache[location] end
        assert(not resolving[location], "Circular package variable reference at " .. location)
        resolving[location] = true
        assert(type(value) ~= "function", "Package options must be values at " .. location)
        local result = value
        if type(value) == "string" then
            result = value:gsub("@%(([%w_:%-%.]+)%)", variable)
            local base = paths and paths[location:gsub("%.%d+", "[]")]
            if base then
                assert(result ~= "", "Package path must be nonempty at " .. location)
                result = path.absolute(result, variable(base))
            end
        elseif type(value) == "table" and value ~= json.purenull then
            assert(not tables[value], "Circular package configuration at " .. location)
            tables[value] = true
            result = {}
            for key, item in pairs(value) do
                local child = location == "" and tostring(key) or location .. "." .. tostring(key)
                result[key] = expand(item, child)
            end
            if json.is_marked_as_array(value) then json.mark_as_array(result) end
            tables[value] = nil
        end
        resolving[location] = nil
        cache[location] = result
        return result
    end
    resolveField = function(name)
        local value = source
        for key in name:gmatch("[^.]+") do
            if type(value) ~= "table" then return nil end
            local child = value[key]
            if child == nil and tonumber(key) then child = value[tonumber(key)] end
            value = child
        end
        if value ~= nil then return expand(value, name) end
    end
    return expand(source, "")
end
