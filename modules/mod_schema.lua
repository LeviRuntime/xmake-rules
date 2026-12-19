import("core.base.json")
import("schema")
import("options", { alias = "package_options" })
import("repository")

local types, common = schema.types()

local dependency = common.object
    * types.shape({
        name = common.nonempty,
        version = types.string:is_optional(),
    }, { open = true, check_all = true })

local dependencies = common.sequence
    * types.array_of(dependency + common.nonempty / function(name)
        return { name = name }
    end)
    / function(value)
        return json.mark_as_array(table.copy(value))
    end

local platform = types.string
    / function(value)
        return value:trim():lower()
    end
    * types.one_of({ "universal", "server", "client" })

local manifestShape = common.object
    * types.shape({
        entry = common.nonempty,
        name = common.nonempty,
        type = common.nonempty + types["nil"] / "native",
        version = common.nonempty:is_optional(),
        platform = platform:is_optional(),
        passive = common.boolean:is_optional(),
        author = types.string:is_optional(),
        description = types.string:is_optional(),
        extraInfo = (common.object * types.map_of(types.string, types.string)):is_optional(),
        dependencies = dependencies:is_optional(),
        optionalDependencies = dependencies:is_optional(),
        conflicts = dependencies:is_optional(),
        loadBefore = dependencies:is_optional(),
    }, { open = true, check_all = true })

local fieldOrder = common.sequence
    * types.array_of(types.string)
    * types.custom(function(value)
        local seen = {}
        for _, key in ipairs(value) do
            if seen[key] then return false, "duplicate field in JSON order: " .. key end
            seen[key] = true
        end
        return true
    end)

local emptyTable = types["nil"] / function() return {} end

local resourceString = (types.string + types.literal(false)):is_optional()
local resourceVersion = (common.nonempty + types.literal(false)):is_optional()
local resourceShape = common.object
    * types.shape({
        file_version = resourceVersion,
        product_version = resourceVersion,
        company_name = resourceString,
        file_description = resourceString,
        internal_name = resourceString,
        original_filename = resourceString,
        product_name = resourceString,
        copyright = (types.string + types.boolean):is_optional(),
        trademarks = resourceString,
        comments = resourceString,
        license = resourceString,
        license_file = resourceVersion,
    }, { check_all = true })

local optionsShape = common.object
    * types.shape({
        output = common.nonempty,
        symbol_output = common.nonempty,
        symbols = common.boolean:is_optional(),
        write_manifest = common.boolean + types["nil"] / true,
        rc = common.object + common.boolean + types["nil"] / false,
        repository_info = common.boolean:is_optional(),
        git_version = common.boolean:is_optional(),
        git_version_hash = common.boolean:is_optional(),
        version_fallback = common.nonempty:is_optional(),
        manifest = common.object + emptyTable,
        assets = common.sequence * types.array_of(types.shape({
            source = common.nonempty,
            destination = common.nonempty,
        }, { open = true, check_all = true })) + emptyTable,
        asset_outputs = common.sequence * types.array_of(common.nonempty) + emptyTable,
        manifest_order = common.object * types.map_of(types.string, fieldOrder) + emptyTable,
    }, { open = true, check_all = true })

function options(value)
    local result = schema.normalize(optionsShape, value, "modpacker options")
    if type(result.rc) == "table" then result.rc = schema.normalize(resourceShape, result.rc, "modpacker.rc") end
    return result
end

function manifest(value)
    return schema.normalize(manifestShape, value, "mod manifest")
end

function configuration(target)
    local settings = target:extraconf("rules", "@xmake-rules/modpacker") or target:extraconf("rules", "modpacker") or {}
    return options(
        package_options.resolve(
            settings,
            target,
            { output = path.join("bin", target:name()), symbol_output = "@(output)" },
            {
                output = "projectdir",
                symbol_output = "projectdir",
                ["assets[].source"] = "projectdir",
                ["assets[].destination"] = "output",
                ["asset_outputs[]"] = "projectdir",
                ["rc.license_file"] = "projectdir",
            }
        )
    )
end

-- Both the linked version resource and packaged manifest use this snapshot.
function resolve_manifest(target, options)
    local result = table.join({ entry = path.filename(target:targetfile()), name = target:name() }, options.manifest)
    if options.repository_info and (result.author == nil or result.description == nil) then
        local info = repository.info(os.projectdir())
        if info then
            for _, field in ipairs({ "author", "description" }) do
                if result[field] == nil and type(info[field]) == "string" and info[field] ~= "" then
                    result[field] = info[field]
                end
            end
        end
    end
    if result.version == nil then
        result.version = options.version_fallback
        if options.git_version then
            result.version = result.version or target:version() or "0.0.0"
            result.version = repository.version(os.projectdir(), options.git_version_hash, result.version)
                or result.version
        end
    end
    result = manifest(result)
    assert(result.entry == path.filename(target:targetfile()), "Mod manifest entry must name the built binary")
    return result
end
