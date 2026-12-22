-- Clink tab-completion for repo_quickcd / repo_quickcd.bat
-- Reads qualified GitHub repos from %LOCALAPPDATA%\repo_quickcd\cache.txt

local function get_data_dir()
    local local_app = os.getenv("LOCALAPPDATA") or ""
    if local_app == "" then
        return nil
    end
    return local_app .. "\\repo_quickcd"
end

local function read_repo_matches()
    local dir = get_data_dir()
    if not dir then
        return {}
    end
    local cache_file = dir .. "\\cache.txt"
    local f = io.open(cache_file, "r")
    if not f then
        -- First-time completion: generate cache silently once
        local p = io.popen('repo_quickcd.bat --refresh --quiet 2>nul')
        if p then
            p:read("*a")
            p:close()
        end
        f = io.open(cache_file, "r")
        if not f then
            return {}
        end
    end

    local matches = {}
    for line in f:lines() do
        line = line:gsub("\r$", "")
        local key, path = line:match("^([^|]+)|([^|]+)")
        if key and path and (not os.isdir or os.isdir(path)) then
            table.insert(matches, {
                match = key,
                description = path,
                type = "arg",
            })
        end
    end
    f:close()
    return matches
end

local function read_list_matches(file_name)
    local dir = get_data_dir()
    if not dir then
        return {}
    end
    local list_file = dir .. "\\" .. file_name
    local f = io.open(list_file, "r")
    if not f then
        return {}
    end
    local matches = {}
    for line in f:lines() do
        line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and not line:match("^#") then
            local path = line:match("^([^|]+)")
            if path then
                path = path:gsub("^%s+", ""):gsub("%s+$", "")
                table.insert(matches, {
                    match = path,
                    type = "arg",
                })
            end
        end
    end
    f:close()
    return matches
end

local function read_root_matches()
    return read_list_matches("roots.txt")
end

local function read_exclude_matches()
    return read_list_matches("exclude.txt")
end

local add_parser = clink.argmatcher():addarg(clink.dirmatches)
local remove_parser = clink.argmatcher():addarg({ read_root_matches })
local exclude_parser = clink.argmatcher():addarg({ read_repo_matches }):loop()
local include_parser = clink.argmatcher():addarg({ read_exclude_matches }):loop()

local parser = clink.argmatcher("repo_quickcd", "repo_quickcd.bat")
parser:addarg({ read_repo_matches })
parser:addflags(
    "-r", "--refresh",
    "-l", "--list",
    "--roots",
    "--add" .. add_parser,
    "--remove" .. remove_parser,
    "--exclude" .. exclude_parser,
    "--include" .. include_parser,
    "--excludes",
    "-h", "--help"
)
parser:adddescriptions({
    ["-r"]        = "重新掃描並更新快取",
    ["--refresh"] = "重新掃描並更新快取",
    ["-l"]        = "列出所有已抓到的 GitHub repo",
    ["--list"]    = "列出所有已抓到的 GitHub repo",
    ["--roots"]   = "顯示掃描根目錄設定",
    ["--add"]     = { " <目錄>", "新增掃描根目錄並重掃" },
    ["--remove"]  = { " <目錄>", "移除掃描根目錄並重掃" },
    ["--exclude"] = { " <repo>", "排除 repo，不再掃描與追蹤" },
    ["--include"] = { " <repo>", "取消排除 repo" },
    ["--excludes"] = "顯示排除清單",
    ["-h"]        = "顯示說明",
    ["--help"]    = "顯示說明",
})
