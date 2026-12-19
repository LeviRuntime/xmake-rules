import("schema")
import("options", { alias = "package_options" })

local types, common = schema.types()

local patterns = common.sequence * types.array_of(common.nonempty) * types.custom(function(value)
    return #value > 0, "expected at least one header pattern"
end)

local suffixes = common.sequence * types.array_of(types.string * types.pattern("^%.[%w_%-]+%.h$"))

local optionsShape = common.object * types.shape({
    output = common.nonempty,
    root = common.nonempty,
    include_output = common.nonempty,
    lib_output = common.nonempty,
    bin_output = common.nonempty,
    mode = types.one_of({"whitelist", "blacklist"}) + types["nil"] / "whitelist",
    match = types.one_of({"exact", "glob", "lua_pattern", "regex"}) + types["nil"] / "glob",
    patterns = patterns,
    strip_suffixes = suffixes + types["nil"] / function() return {".public.h", ".p.h"} end,
    fix_includes = common.boolean + types["nil"] / true,
    binary = common.boolean + types["nil"] / true,
    artifacts = common.boolean + types["nil"] / false
}, { open = true, check_all = true })

function options(value)
    return schema.normalize(optionsShape, value, "sdkpacker options")
end

function configuration(owner)
    local settings = owner:extraconf("rules", "@xmake-rules/sdkpacker") or owner:extraconf("rules", "sdkpacker") or {}
    return options(package_options.resolve(
        settings,
        owner,
        {
            output = "build/sdk-package",
            root = "src",
            include_output = "@(output)/include",
            lib_output = "@(output)/lib",
            bin_output = "@(output)/bin"
        },
        {
            output = "projectdir",
            root = "projectdir",
            include_output = "projectdir",
            lib_output = "projectdir",
            bin_output = "projectdir"
        }
    ))
end
