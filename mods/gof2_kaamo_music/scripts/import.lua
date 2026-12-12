local music = KaamoMusic
local manager = game.type("GoF2Remake.Modding.ModManager")
local receipt_file = "import/receipt.txt"
local playback_file = "import/playback.txt"
local pending_import
local pending_playback
local active_playback
local sequence = 0
local message = ""
local scan_custom_next = false
local external_revision = ""
local external_libraries = {}
local external_tracks = {}
local last_catalog_refresh = 0
local last_playback_poll = 0
local last_sync = 0
local message_expiry = 0

local function text(zh, en) return music.text(zh, en) end

local function say(value, duration)
    message = value or ""
    message_expiry = duration and (Time.unscaledTime + duration) or math.huge
end

local function token()
    sequence = sequence + 1
    return string.format("%d-%d-%d", Time.frameCount, sequence, math.random(100000, 999999))
end

local function refresh_external_catalog()
    local ok, catalog = pcall(game.readJson, "import/libraries.json")
    if not ok or not catalog then return end
    local revision = catalog.revision or ""
    if revision == external_revision then return end
    external_revision = revision
    external_libraries, external_tracks = {}, {}
    local library_names = {}
    for _, library in ipairs(catalog.libraries or {}) do
        external_libraries[#external_libraries + 1] = {
            id = library.id,
            name = library.name,
            available = library.available == true,
        }
        library_names[library.id] = library.name
    end
    for _, track in ipairs(catalog.tracks or {}) do
        external_tracks[#external_tracks + 1] = {
            id = "external/" .. track.id,
            external_id = track.id,
            library = track.library,
            zh = track.name,
            en = track.name,
            caption = track.name .. "  ·  " .. track.relative,
            group = { zh = "外部曲库 · " .. (library_names[track.library] or track.library),
                en = "External library · " .. (library_names[track.library] or track.library) },
            external = true,
        }
    end
end

local function start_import(kind, id)
    if pending_import then return end
    local request = token()
    pending_import = { id = request, kind = kind, check = 0, expiry = Time.unscaledTime + 8 }
    local suffix = id and (" " .. id) or ""
    game.log("[GoF2MusicImport] " .. request .. " " .. kind .. suffix)
    if kind == "files" then say(text("正在打开歌曲选择窗口…", "Opening the song picker…"))
    elseif kind == "register" then say(text("正在打开曲库文件夹选择窗口…", "Opening the library folder picker…"))
    elseif kind == "remove" then say(text("正在移除曲库登记…", "Removing the library registration…"))
    else say(text("正在刷新曲库…", "Refreshing music libraries…")) end
end

local function read_receipt(path)
    local ok, body = pcall(game.readText, path)
    if not ok or not body then return end
    local id, state, count = body:match("^([%w_-]+)\r?\n(%a+)\r?\n(%d+)")
    if not id then return end
    return id, state, tonumber(count)
end

local function poll_import(now)
    local pending = pending_import
    if not pending or now < pending.check then return end
    pending.check = now + 0.25
    local id, state, count = read_receipt(receipt_file)
    if id == pending.id then
        if state == "open" and (not pending.opened or now - pending.opened < 1800) then
            pending.opened = pending.opened or now
            say(pending.kind == "register"
                and text("请在 Windows 窗口中选择曲库文件夹。歌曲不会复制。", "Choose a music folder. Tracks stay where they are.")
                or text("请在 Windows 窗口中选择歌曲。", "Choose songs in the Windows picker."))
            return
        end
        pending_import = nil
        if state == "ok" then
            if pending.kind == "files" then
                local scanned = pcall(function() manager.Scan() end)
                if scanned then scan_custom_next = count else say(text("歌曲已复制。重新进入游戏可刷新。", "Files copied. Reopen the game to refresh."), 8) end
            else
                refresh_external_catalog()
                say(pending.kind == "remove"
                    and text("已移除曲库登记，原文件保留。", "Library registration removed. Original files remain.")
                    or text("曲库已更新。", "Music libraries updated."), 8)
            end
        elseif state == "cancel" then say("")
        elseif state == "error" then say(text("操作失败，请检查导入助手。", "The operation failed. Check the import helper."), 8)
        else say(text("没有新的歌曲可添加。", "No new tracks to add."), 8) end
    elseif now >= pending.expiry then
        pending_import = nil
        say(text("请先启动模组附带的 Windows 导入助手。", "Start the Windows import helper included with the mod."), 8)
    end
end

local function poll_playback(now)
    if not pending_playback and not active_playback then return end
    if now < last_playback_poll then return end
    last_playback_poll = now + 0.25
    local id, state = read_receipt(playback_file)
    if pending_playback and id == pending_playback.id then
        if state == "playing" then
            local request = pending_playback
            pending_playback = nil
            active_playback = request
            request.done(true)
        elseif state == "error" or state == "idle" then
            local request = pending_playback
            pending_playback = nil
            request.done(false)
        end
    elseif active_playback and id == active_playback.id and (state == "idle" or state == "error") then
        active_playback = nil
    end
    if pending_playback and now >= pending_playback.expiry then
        local request = pending_playback
        pending_playback = nil
        request.done(false)
    end
end

game.on("lateUpdate", function()
    local now = Time.unscaledTime
    if scan_custom_next then
        local count = scan_custom_next
        scan_custom_next = false
        music.reload_custom()
        say(text("已添加 " .. count .. " 首歌曲。", "Added " .. count .. " song(s)."), 8)
    end
    poll_import(now)
    poll_playback(now)
    if now >= last_catalog_refresh then
        last_catalog_refresh = now + 0.75
        refresh_external_catalog()
    end
    if message ~= "" and now >= message_expiry then message = "" end
end)

KaamoMusicImport = {
    start = start_import,
    status = function() return message end,
    tracks = function()
        refresh_external_catalog()
        return external_tracks
    end,
    libraries = function()
        refresh_external_catalog()
        return external_libraries
    end,
    revision = function() refresh_external_catalog(); return external_revision end,
    register = function() start_import("register") end,
    refresh = function() start_import("refresh") end,
    remove = function(id) start_import("remove", id) end,
    play = function(id, volume, done)
        if pending_playback then pending_playback.done(false) end
        local request = { id = token(), track = id, done = done, expiry = Time.unscaledTime + 15 }
        active_playback = nil
        pending_playback = request
        game.log(string.format("[GoF2MusicPlayback] %s play %s %.4f", request.id, id, 0))
    end,
    sync = function(paused, volume)
        local request = active_playback or pending_playback
        if not request then return end
        local now = Time.unscaledTime
        if now < last_sync then return end
        last_sync = now + 2
        if pending_playback then volume = 0; paused = false end
        game.log(string.format("[GoF2MusicPlayback] %s sync %d %.4f", request.id, paused and 1 or 0,
            math.max(0, math.min(1, volume))))
    end,
    stop = function()
        local request = pending_playback or active_playback
        if not request then return end
        pending_playback, active_playback = nil, nil
        game.log("[GoF2MusicPlayback] " .. request.id .. " stop")
    end,
    active = function() return active_playback ~= nil or pending_playback ~= nil end,
    playback_status = function()
        if active_playback then return "playing" end
        if pending_playback then return "opening" end
        return "idle"
    end,
}
