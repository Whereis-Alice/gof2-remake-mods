local music = KaamoMusic
local manager = game.type("GoF2Remake.Modding.ModManager")
local receipt = "import/receipt.txt"
local pending
local sequence = 0
local message = ""
local refresh_next_frame = false

local function text(zh, en) return music.text(zh, en) end

local function start(kind)
    if pending or refresh_next_frame then return end
    if kind ~= "files" and kind ~= "folder" then return end
    sequence = sequence + 1
    local token = string.format("%d-%d-%d", Time.frameCount, sequence, math.random(100000, 999999))
    pending = { token = token, check = 0, expiry = Time.unscaledTime + 8 }
    message = text("正在打开 Windows 文件选择窗口…", "Opening the Windows picker…")
    game.log("[GoF2MusicImport] " .. token .. " " .. kind)
end

game.on("lateUpdate", function()
    if refresh_next_frame then
        local count = refresh_next_frame
        refresh_next_frame = false
        music.reload_custom()
        message = text("已添加 " .. count .. " 首歌曲。", "Added " .. count .. " track(s).")
    end
    if not pending then return end
    local now = Time.unscaledTime
    if now < pending.check then return end
    pending.check = now + 0.25
    local ok, body = pcall(game.readText, receipt)
    local token, state, count
    if ok and body then token, state, count = body:match("^([%w_-]+)\r?\n(%a+)\r?\n(%d+)") end
    if token == pending.token then
        if state == "open" and (not pending.opened or now - pending.opened < 1800) then
            pending.opened = pending.opened or now
            message = text("请在 Windows 窗口中选择歌曲或文件夹。", "Choose songs or a folder in the Windows picker.")
            return
        end
        pending = nil
        if state == "ok" and tonumber(count) > 0 then
            local scanned = pcall(function() manager.Scan() end)
            if scanned then
                refresh_next_frame = tonumber(count)
                message = text("正在刷新曲库…", "Refreshing the library…")
            else
                message = text("歌曲已复制。重新进入游戏可刷新曲库。", "Files copied. Reopen the game to refresh the library.")
            end
        elseif state == "ok" then
            message = text("没有新的歌曲可添加。", "No new tracks to add.")
        elseif state == "cancel" then
            message = ""
        else
            message = text("导入未完成，请检查 Windows 导入助手。", "Import did not complete. Check the Windows helper.")
        end
    elseif now >= pending.expiry then
        pending = nil
        message = text("请先启动模组附带的 Windows 导入助手。", "Start the Windows import helper included with the mod.")
    end
end)

KaamoMusicImport = {
    start = start,
    status = function() return message end,
}
