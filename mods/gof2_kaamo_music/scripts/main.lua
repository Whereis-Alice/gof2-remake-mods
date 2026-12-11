local club = game.type("GoF2Remake.Data.KaamoClub")
local settings = game.type("GoF2Remake.Data.Settings")

-- StationLevel.music is indexed in the order of StationTables.Music.
local station_tracks = {
    { id = "terran",       zh = "地球空间站",   en = "Terran Station" },
    { id = "vossk",        zh = "沃斯克空间站", en = "Vossk Station" },
    { id = "nivelian",     zh = "尼维利亚空间站", en = "Nivelian Station" },
    { id = "midorian",     zh = "米多空间站",   en = "Midorian Station" },
    { id = "home_base",    zh = "卡莫俱乐部",   en = "Kaamo Club" },
    { id = "valkyrie",     zh = "瓦尔基里",     en = "Valkyrie" },
    { id = "deep_science", zh = "深空科研所",   en = "Deep Science Station" },
}
local default_track = { id = "default", zh = "默认音乐", en = "Default music" }
local audio_extensions = { ogg = true, mp3 = true, wav = true }
local custom_tracks = {}

for _, path in ipairs(game.files("tracks")) do
    local name, extension = path:match("^[^/]+/([^/]+%.([^/%.]+))$")
    if name and audio_extensions[extension:lower()] then
        custom_tracks[#custom_tracks + 1] = { id = path, zh = name, en = name, file = path }
    end
end
table.sort(custom_tracks, function(a, b) return a.file:lower() < b.file:lower() end)

local current
local next_check = 0

local function text(zh, en)
    if tostring(settings.Language):lower():sub(1, 2) == "zh" then return zh end
    return en
end

local function label(track)
    return text(track.zh, track.en)
end

local function level()
    if game.multiplayer() ~= "none" then return nil end
    local station = game.station()
    if station and station.Station and station.Station.index == club.Station then return station end
end

local function play(source, clip, loop)
    if source.clip == clip and source.loop == loop and (not clip or source.isPlaying) then return end
    source:Stop()
    source.clip = clip
    source.loop = loop
    if clip then source:Play() end
end

local function select_track(state, id, remember)
    -- Only the latest selection for this visit can complete an asynchronous load.
    local request = {}
    state.request = request
    state.pending = nil
    state.error = nil
    local track = state.by_id[id]
    if not track then
        state.error = text("找不到这首曲目", "Track unavailable")
        return
    end

    local function apply(clip)
        if current ~= state or state.request ~= request then return end
        local station = level()
        if station ~= state.level or station.PlayerDeparting then
            state.pending = nil
            return
        end
        state.pending = nil
        if not clip and track ~= default_track then
            state.error = text("无法播放：", "Could not play: ") .. label(track)
            return
        end
        local loop = track ~= default_track or state.original_loop
        play(state.source, clip, loop)
        state.applied = track ~= default_track and clip or nil
        state.playing = track
        if remember and game.config.track ~= id then
            game.config.track = id
            game.saveConfig()
        end
    end

    if track.file then
        state.pending = track
        local ok, found = pcall(game.sound, track.file, apply)
        if not ok or found == false then apply(nil) end
    elseif track == default_track then
        apply(state.original_clip)
    else
        apply(track.clip)
    end
end

local function refresh(station)
    if current and current.level == station then return current end
    current = nil
    if not station or station.PlayerDeparting or not station.musicSource then return nil end
    local source = station.musicSource
    local state = {
        level = station,
        source = source,
        original_clip = source.clip,
        original_loop = source.loop,
        playing = default_track,
        list = { default_track },
        by_id = { default = default_track },
    }
    local clips = game.field(station, "music") or {}
    for i, info in ipairs(station_tracks) do
        if clips[i] then
            local track = { id = info.id, zh = info.zh, en = info.en, clip = clips[i] }
            state.list[#state.list + 1] = track
            state.by_id[track.id] = track
        end
    end
    for _, track in ipairs(custom_tracks) do
        state.list[#state.list + 1] = track
        state.by_id[track.id] = track
    end
    current = state
    local saved = game.config.track
    if type(saved) == "string" and saved ~= default_track.id then select_track(state, saved, false) end
    return state
end

game.on("lateUpdate", function()
    if Time.unscaledTime < next_check then return end
    next_check = Time.unscaledTime + 0.2
    refresh(level())
end)

game.on("stop", function()
    local state = current
    current = nil
    if state and state.applied and level() == state.level and state.source.clip == state.applied then
        play(state.source, state.original_clip, state.original_loop)
    end
end)

KaamoMusic = {
    level = level,
    text = text,
    tracks = function()
        local state = refresh(level())
        local result = {}
        for _, track in ipairs(state and state.list or {}) do
            result[#result + 1] = { id = track.id, label = label(track) }
        end
        return result
    end,
    status = function()
        local state = current
        if not state then return "" end
        if state.pending then return text("正在加载：", "Loading: ") .. label(state.pending) end
        local playing = text("正在播放：", "Now playing: ") .. label(state.playing)
        if state.error then return state.error .. "\n" .. playing end
        return playing
    end,
    select = function(id)
        local station = level()
        if not station or station.PlayerDeparting then return end
        local state = refresh(station)
        if state then select_track(state, id, true) end
    end,
}
