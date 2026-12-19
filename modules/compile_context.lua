import("core.base.json")
import("core.tool.compiler")

function _write(file, content)
    os.mkdir(path.directory(file))
    if not os.isfile(file) or io.readfile(file) ~= content then io.writefile(file, content) end
end

-- Preserve the compiler's native command line. The generator's compilation
-- database reader removes build-only actions and transfers semantic flags.
function command(target, source, output)
    local flags = compiler.compflags(source, { target = target, sourcekind = "cxx" })
    local program, arguments = compiler.compargv(source, target:objectfile(source), {
        target = target, sourcekind = "cxx", rawargs = true, compflags = flags
    })
    local file = path.join(output, "compile_commands.json")
    _write(file, json.encode({
        {
            directory = os.curdir(),
            file = path.absolute(source),
            arguments = table.join({program}, arguments)
        }
    }, { pretty = true }) .. "\n")
    return file, flags
end

function source(target, selected)
    if selected then return selected end
    local source, context
    for _, file in ipairs(target:sourcefiles()) do
        if table.contains({".cpp", ".cxx", ".cc"}, path.extension(file):lower()) then
            local flags = table.concat(compiler.compflags(file, { target = target, sourcekind = "cxx" }), "\n")
            assert(not context or context == flags, "Different C++ compilation contexts; select metadata.source explicitly")
            source, context = source or file, flags
        end
    end
    return assert(source, "Metadata export requires a C++ source or explicit source option")
end

function include_paths(flags)
    local result, index = {}, 1
    while index <= #flags do
        local flag = flags[index]
        for _, prefix in ipairs({"/external:I", "-external:I", "/imsvc", "-imsvc", "-isystem", "-iquote", "-idirafter", "-I", "/I"}) do
            if flag:startswith(prefix) then
                local directory = flag:sub(#prefix + 1)
                if directory == "" then
                    index = index + 1
                    directory = flags[index]
                end
                result[#result + 1] = path.absolute(assert(directory, "Missing compiler include directory"))
                break
            end
        end
        index = index + 1
    end
    return result
end
