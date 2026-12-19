import("schema")

local types, common = schema.types()
local list = common.sequence * types.array_of(common.nonempty)
local empty = types["nil"] / function() return {} end
local owner = common.object
    * types.shape({
        name = common.nonempty,
        root = common.nonempty,
        links = list + empty,
        linkfiles = list + empty,
        libraries = list + empty,
    }, { open = true, check_all = true })
local optionsShape = common.object
    * types.shape({
        generator = common.nonempty,
        name = common.nonempty,
        output = common.nonempty,
        workdir = common.nonempty,
        destination = common.nonempty,
        source = common.nonempty:is_optional(),
        roots = list + empty,
        headers = list + empty,
        scans = list + empty,
        dependencies = list + empty,
        exports = list + empty,
        flags = list + empty,
        owners = common.sequence * types.array_of(owner) + empty,
        full = common.boolean + types["nil"] / false,
        separate_dependencies = common.boolean + types["nil"] / false,
        incremental = common.boolean + types["nil"] / true,
        reproducible = common.boolean + types["nil"] / true,
    }, { open = true, check_all = true })

function options(value)
    return schema.normalize(optionsShape, value, "metadata options")
end
