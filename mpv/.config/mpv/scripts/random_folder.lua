-- Pick a random video folder and play it immediately.
-- Options: script-opts/random_folder.conf (depth=5)

local utils = require("mp.utils")
local options = { depth = 5 }
require("mp.options").read_options(options, "random_folder")

local EXTENSIONS = {
    "3gp", "avi", "flv", "m2ts", "m4v",
    "mkv", "mov", "mp4", "mpeg", "mpg",
    "ogv", "ts", "vob", "webm", "wmv",
}

local depth = math.max(1, math.floor(tonumber(options.depth) or 5))
local first_file_dir
local scanning = false

math.randomseed(os.time())

-- Remember the directory of the first local file.
local function remember_first_file()
    if first_file_dir then return end

    local path = mp.get_property("path")
    if not path or path == "" or path:match("^%a[%w+.-]*://") then
        return
    end

    if path:sub(1, 1) ~= "/" then
        local cwd = mp.get_property("working-directory")
        if not cwd then return end
        path = utils.join_path(cwd, path)
    end

    first_file_dir = path:match("^(.*)/[^/]+$") or "/"
    if first_file_dir == "" then first_file_dir = "/" end

    mp.msg.info("random_folder: root = " .. first_file_dir)
end


-- Build GNU find arguments.
local function find_args(root)
    local args = {
        "find", root,
        "-mindepth", "1",
        "-maxdepth", tostring(depth + 1),
        "(", "-type", "d", "-name", ".*", "-prune", ")",
        "-o",
        "(", "-type", "d", "-printf", "d %p\\0", ")",
        "-o",
        "(", "-type", "f", "!", "-name", ".*", "(",
    }

    for i, ext in ipairs(EXTENSIONS) do
        if i > 1 then args[#args + 1] = "-o" end
        args[#args + 1] = "-iname"
        args[#args + 1] = "*." .. ext
    end

    args[#args + 1] = ")"
    args[#args + 1] = "-printf"
    args[#args + 1] = "f %p\\0"
    args[#args + 1] = ")"

    return args
end


-- Group files by their parent directory; the root folder itself is a candidate.
local function collect_dirs(root, output)
    local dirs = { [root] = {} }

    for entry in (output or ""):gmatch("([^%z]+)%z") do
        local kind, path = entry:match("^([df]) (.*)$")

        if kind == "d" then
            dirs[path] = {}
        elseif kind == "f" then
            local dir = path:match("^(.*)/[^/]+$")
            if dirs[dir] then
                dirs[dir][#dirs[dir] + 1] = path
            end
        end
    end

    return dirs
end


-- Replace the playlist and start playing the selected folder.
local function play_random(root, output)
    local dirs = collect_dirs(root, output)
    local candidates = {}

    for dir, files in pairs(dirs) do
        if #files > 0 then
            candidates[#candidates + 1] = dir
        end
    end

    if #candidates == 0 then
        mp.osd_message("random_folder: no videos found under " .. root, 3)
        return
    end

    local dir = candidates[math.random(#candidates)]
    local files = dirs[dir]
    table.sort(files)

    mp.commandv("loadfile", files[1], "replace")

    for i = 2, #files do
        mp.commandv("loadfile", files[i], "append")
    end

    mp.osd_message(
        string.format("random_folder: playing %d video(s) from %s", #files, dir),
        3
    )

    mp.msg.info("random_folder: selected " .. dir)
end


-- Scan asynchronously.
local function pick_random()
    if scanning then
        mp.osd_message("random_folder: scan already in progress")
        return
    end

    local root = first_file_dir or mp.get_property("working-directory")
    if not root or root == "" then
        mp.osd_message("random_folder: no directory available")
        return
    end

    scanning = true

    mp.command_native_async({
        name = "subprocess",
        args = find_args(root),
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, result, err)
        scanning = false

        if not success or not result or result.status < 0 then
            mp.msg.error("random_folder: " .. tostring(
                err or (result and result.error_string) or "find failed"
            ))
            mp.osd_message("random_folder: scan failed")
            return
        end

        if result.status ~= 0 then
            mp.msg.warn("random_folder: " .. (result.stderr or "find warning"))
        end

        play_random(root, result.stdout)
    end)
end


-- Initialization.
mp.register_event("file-loaded", remember_first_file)
remember_first_file()

mp.add_key_binding("", "pick", pick_random, { repeatable = false })
