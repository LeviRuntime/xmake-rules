import("core.base.json")

local yearRanges = {}
local repositoryInfos = {}

-- Repository metadata is optional: unavailable tools or queries leave it unset.
function _query(tool, arguments, project)
    local run = function()
        return os.iorunv(tool, arguments, { curdir = project, timeout = 5000 }):trim()
    end
    -- An unmanaged coroutine uses native process waits. Keep bounded Windows
    -- queries out of Xmake's scheduler: timeout/reap can register a process twice.
    if is_host("windows") then run = coroutine.wrap(run) end
    local result, failure
    try({
        function() result = run() end,
        catch({ function(errors) failure = errors end }),
    })
    return result, failure
end

-- Compare repository identities across HTTPS, SSH and SCP-style Git remotes.
function _identity(url)
    if type(url) ~= "string" then return nil end
    local host, name = url:match("^%a[%w+.-]*://([^/]+)/(.+)$")
    if not host then
        host, name = url:match("^([^/:]+):(.+)$")
    end
    if not host then return nil end
    host = host:gsub("^.*@", "")
    name = name:gsub("/+$", ""):gsub("%.git$", "")
    if not name:match("^[^/]+/[^/]+$") then return nil end
    return (host .. "/" .. name):lower()
end

function _actions_info(project)
    if os.getenv("GITHUB_ACTIONS") ~= "true" or os.getenv("GH_REPO") or os.getenv("GH_HOST") then return nil end
    local eventPath = os.getenv("GITHUB_EVENT_PATH")
    if not eventPath or not os.isfile(eventPath) then return nil end
    local event = try({ function() return json.decode(io.readfile(eventPath)) end })
    local repo = type(event) == "table" and event.repository
    if type(repo) ~= "table" or type(repo.full_name) ~= "string" then return nil end
    -- With multiple remotes, gh may select an upstream/default repository.
    if _query("git", { "remote" }, project) ~= "origin" then return nil end
    local server = os.getenv("GITHUB_SERVER_URL") or "https://github.com"
    local expected = _identity(server .. "/" .. repo.full_name)
    local remote = _query("git", { "remote", "get-url", "origin" }, project)
    if not expected or _identity(remote) ~= expected then return nil end
    -- full_name identifies the owner even in push payloads without owner.login.
    return {
        author = repo.full_name:match("^([^/]+)/[^/]+$"),
        description = type(repo.description) == "string" and repo.description or nil,
    }
end

function info(project)
    local key = path.absolute(project) .. ":" .. (os.getenv("GH_HOST") or "") .. ":" .. (os.getenv("GH_REPO") or "")
    if repositoryInfos[key] then return repositoryInfos[key].value end
    local result = _actions_info(project)
    if result then
        vprint("repository metadata: GitHub Actions event")
        repositoryInfos[key] = { value = result }
        return result
    end
    local started = os.mclock()
    local failure
    local output
    output, failure = _query("gh", {
        "api",
        "repos/{owner}/{repo}",
        "--cache",
        "1h",
        "--jq",
        "{author: .owner.login, description: .description}",
    }, project)
    if output then
        try({
            function()
                result = json.decode(output)
                assert(type(result) == "table", "Expected a repository metadata object")
            end,
            catch({
                function(errors)
                    failure = errors
                    result = nil
                end,
            }),
        })
    end
    if failure then
        local message = type(failure) == "table" and failure.errors or tostring(failure)
        local stderr = type(failure) == "table" and failure.stderr
        if stderr and stderr ~= "" and not (message or ""):find(stderr, 1, true) then
            message = (message or "") .. "\n" .. stderr
        end
        vprint(
            "repository metadata: gh query failed after %d ms: %s",
            os.mclock() - started,
            message or "Unknown error"
        )
    else
        vprint("repository metadata: gh query completed in %d ms", os.mclock() - started)
    end
    -- All targets use the same snapshot, including an unavailable result.
    repositoryInfos[key] = { value = result }
    return result
end

function version(project, withHash, fallback)
    local tag = _query("git", { "describe", "--tags", "--abbrev=0", "--match", "v[0-9]*" }, project)
    local base, suffix
    if tag then
        base, suffix = tag:match("^v?(%d+%.%d+%.%d+)(.*)$")
    end
    local result = fallback
    if base and (suffix == "" or suffix:match("^%-[%w%.%-]+$")) then result = base .. suffix end
    if result and withHash then
        local hash = _query("git", { "rev-parse", "--short", "HEAD" }, project)
        if hash and hash:match("^[0-9a-fA-F]+$") then
            result = result .. (result:find("+", 1, true) and "." or "+") .. hash
        end
    end
    return result
end

-- Use the extrema of stored committer dates, not traversal order or the
-- current clock. A shallow boundary cannot establish the repository's range.
function years(project)
    local head = _query("git", { "rev-parse", "--verify", "HEAD" }, project)
    if not head then return nil, "Git history is unavailable or has no commits" end
    local key = path.absolute(project) .. ":" .. head
    if yearRanges[key] then return yearRanges[key] end
    local shallow = _query("git", { "rev-parse", "--is-shallow-repository" }, project)
    if shallow ~= "false" then
        return nil,
            shallow == "true" and "Git history is shallow; fetch the complete history"
                or "Cannot check Git history completeness"
    end
    local dates = _query("git", { "log", "--no-show-signature", "--no-color", "--format=%cs", "HEAD" }, project)
    if not dates then return nil, "Cannot read Git commit dates" end
    local first, last
    for date in dates:gmatch("[^\r\n]+") do
        local year = date:match("^(%d%d%d%d)%-%d%d%-%d%d$")
        if not year then return nil, "Invalid Git commit date: " .. date end
        if not first or year < first then first = year end
        if not last or year > last then last = year end
    end
    if not first then return nil, "Git history has no commit dates" end
    local result = first == last and first or first .. "-" .. last
    yearRanges[key] = result
    return result
end
