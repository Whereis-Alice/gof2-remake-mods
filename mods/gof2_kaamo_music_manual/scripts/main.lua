local settings = game.type("GoF2Remake.Data.Settings")
local audio_index = game.type("GoF2Remake.Modding.GameAudioIndex")

local default_track = { id = "default", zh = "默认音乐", en = "Default music" }
local tracks = { default_track }
local by_id = { default = default_track }

local function add(track)
    tracks[#tracks + 1] = track
    by_id[track.id] = track
end

-- Track keys are the clip names used by the game's GameAudioIndex, without file extensions.
local soundtracks = {
    { zh = "空间站", en = "Stations", entries = {
        { "Station_Terraner", "地球空间站", "Terran Station", "terran" },
        { "Station_Vossk", "沃斯克空间站", "Vossk Station", "vossk" },
        { "Station_Nivelianer", "尼维利亚空间站", "Nivelian Station", "nivelian" },
        { "Station_Midorianer", "米多空间站", "Midorian Station", "midorian" },
        { "HomeBase_Station", "卡莫俱乐部", "Kaamo Club", "home_base" },
        { "Station_Valkyrie", "瓦尔基里", "Valkyrie", "valkyrie" },
        { "DeepScience_Station_02", "深空科研所", "Deep Science Station", "deep_science" },
    } },
    { zh = "太空巡航", en = "Spaceflight", entries = {
        { "Space_Terraner", "地球领空", "Terran Space" },
        { "Space_Vossk", "沃斯克领空", "Vossk Space" },
        { "Space_Nivelianer", "尼维利亚领空", "Nivelian Space" },
        { "Space_Midorianer", "米多领空", "Midorian Space" },
        { "HomeBase_NoCombat", "卡莫外太空", "Kaamo Space" },
        { "Space_NoCombat_Valkyrie", "瓦尔基里外太空", "Valkyrie Space" },
        { "Space_NoCombat_Void", "虚空星域（主菜单）", "Void Space / Main Menu" },
        { "GOF2_DeepScience_Space", "深空科研所外太空", "Deep Science Space" },
    } },
    { zh = "战斗", en = "Combat", entries = {
        { "Space_Battle_Low", "太空战斗 · 低强度", "Space Battle · Low" },
        { "Space_Battle_Medium", "太空战斗 · 中强度", "Space Battle · Medium" },
        { "Space_Battle_Full", "太空战斗 · 高强度", "Space Battle · High" },
        { "Music_Space_Battle_Full_Loop", "太空战斗 · 高强度循环版", "Space Battle · High Loop" },
        { "Space_Battle_Void", "虚空战斗", "Void Battle" },
    } },
    { zh = "主线与过场", en = "Story and Cutscenes", entries = {
        { "IntroAtmo_02", "开场", "Intro" },
        { "TimeShift_Start", "时空跳跃", "Time Shift" },
        { "Errkt_CutSeq_01", "埃尔克特过场", "Errkt Cutscene" },
        { "OutroSong_02b", "尾声", "Outro" },
    } },
    { zh = "瓦尔基里 DLC", en = "Valkyrie DLC", entries = {
        { "DeepScienceAttacked_02", "深空科研所遇袭", "Deep Science Attacked" },
        { "ValkyrieBattlemode_CutSeq_01", "瓦尔基里战斗过场", "Valkyrie Battle Cutscene" },
    } },
    { zh = "超新星 DLC", en = "Supernova DLC", entries = {
        { "20120527_GOF2_Addon_GammarRaySystems", "伽马射线星系", "Gamma-Ray Systems" },
        { "20120527_GOF2_Addon_StealthFighter1", "幽影部队战斗 1", "Specter Battle 1" },
        { "20120527_GOF2_Addon_StealthFighter2", "幽影部队战斗 2", "Specter Battle 2" },
        { "20120527_GOF2_Addon_WantedBoardCriminal", "通缉目标", "Wanted Criminal" },
        { "GOF2SN_CS_126_Trunt1_02", "特伦特过场", "Trunt Cutscene" },
        { "GOF2_Mission_102_CutScene", "任务 102 · 过场", "Mission 102 · Cutscene" },
        { "GOF2_Mission_102_CutScene_Loop", "任务 102 · 循环 1", "Mission 102 · Loop 1" },
        { "GOF2_Mission_102_CutScene_Loop_2", "任务 102 · 循环 2", "Mission 102 · Loop 2" },
        { "GOF2_SN_CS_1_02", "超新星 · 过场 1", "Supernova · Cutscene 1" },
    } },
}

for _, group in ipairs(soundtracks) do
    for index, entry in ipairs(group.entries) do
        add({ id = entry[4] or entry[1], clip = entry[1], zh = entry[2], en = entry[3],
            group = group, station_index = entry[4] and index })
    end
end

local audio_extensions = { ogg = true, mp3 = true, wav = true }
local custom_group = { zh = "自定义音乐", en = "Custom Music" }
local custom_tracks = {}
local track_revision = 0

local function reload_custom()
    for _, track in ipairs(custom_tracks) do by_id[track.id] = nil end
    custom_tracks = {}
    for _, path in ipairs(game.files("tracks")) do
        local name, extension = path:match("/([^/]+%.([^/%.]+))$")
        if name and audio_extensions[extension:lower()] then
            local folder = path:match("^[^/]+/(.+)/[^/]+$")
            local caption = folder and (name .. "  ·  " .. folder) or name
            local track = { id = path, zh = name, en = name, file = path, group = custom_group, caption = caption }
            custom_tracks[#custom_tracks + 1] = track
            by_id[track.id] = track
        end
    end
    table.sort(custom_tracks, function(a, b) return a.file:lower() < b.file:lower() end)
    track_revision = track_revision + 1
end

reload_custom()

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
    if station and station.Station and station.musicSource then return station end
end

local function play(source, clip, loop)
    if source.clip == clip and source.loop == loop and (not clip or source.isPlaying) then return end
    source:Stop()
    source.clip = clip
    source.loop = loop
    if clip then source:Play() end
end

local function soundtrack_clip(station, track)
    local ok, clip = pcall(function() return audio_index.Clip(track.clip) end)
    if ok and clip then return clip end
    -- An older/missing audio index can still play the station scene's seven direct references.
    if station and track.station_index then
        local found, station_clips = pcall(game.field, station, "music")
        if found and station_clips then return station_clips[track.station_index] end
    end
end

local function select_track(state, id, remember)
    -- Only the latest selection for this visit can complete an asynchronous load.
    local request = {}
    state.request = request
    state.pending = nil
    state.error = nil
    local track = by_id[id]
    if not track then
        state.error = text("找不到这首曲目", "Track unavailable")
        return
    end

    local function apply(clip)
        if state.request ~= request then return end
        if not state.available() then
            state.pending = nil
            return
        end
        state.pending = nil
        if not clip and track ~= default_track then
            state.error = text("无法播放：", "Could not play: ") .. label(track)
            return
        end
        if not state.apply(clip) then
            state.error = text("无法播放：", "Could not play: ") .. label(track)
            return
        end
        state.playing = track
        state.startedAt = Time.unscaledTime
        state.endedRequest = nil
        if remember and game.config[state.preference] ~= id then
            game.config[state.preference] = id
            game.saveConfig()
        end
    end

    if track.file then
        state.pending = track
        local ok, found = pcall(game.sound, track.file, apply)
        if not ok or found == false then apply(nil) end
    elseif track == default_track then
        apply(nil)
    else
        apply(soundtrack_clip(state.station, track))
    end
end

local function catalog()
    local result = {}
    local function collect(group)
        for _, track in ipairs(group) do
            result[#result + 1] = { id = track.id, label = track.caption or label(track),
                group = track.group and label(track.group),
                category = track.group and track.group.en,
                category_label = track.group and label(track.group),
                library = track.library }
        end
    end
    collect(tracks)
    collect(custom_tracks)
    return result
end

local function status(state)
    if not state then return "" end
    if state.pending then return text("正在加载：", "Loading: ") .. label(state.pending) end
    local playing = text("正在播放：", "Now playing: ") .. label(state.playing)
    if state.error then return state.error .. "\n" .. playing end
    return playing
end

local function playback_mode()
    local mode = game.config.musicPlaybackMode
    if mode == "random" or mode == "repeat_one" then return mode end
    return "sequential"
end

local function set_playback_mode(mode)
    if mode ~= "sequential" and mode ~= "repeat_one" and mode ~= "random" then return end
    if playback_mode() == mode then return end
    game.config.musicPlaybackMode = mode
    game.saveConfig()
end

local function next_in_group(track)
    if not track or not track.group then return nil end
    if playback_mode() == "repeat_one" then return track end
    local peers = {}
    for _, candidate in ipairs(tracks) do
        if candidate.group == track.group then peers[#peers + 1] = candidate end
    end
    for _, candidate in ipairs(custom_tracks) do
        if candidate.group == track.group then peers[#peers + 1] = candidate end
    end
    if #peers == 0 then return nil end

    local current_index = 1
    for index, candidate in ipairs(peers) do
        if candidate.id == track.id then current_index = index; break end
    end
    if playback_mode() == "random" and #peers > 1 then
        local pick = math.random(#peers - 1)
        if pick >= current_index then pick = pick + 1 end
        return peers[pick]
    end
    return peers[current_index % #peers + 1]
end

local function restore(state)
    local saved = game.config[state.preference]
    if type(saved) == "string" and saved ~= default_track.id then select_track(state, saved, false) end
end

local function new_player(preference, available, apply, station, is_playing, is_paused)
    local state = { preference = preference, available = available, apply = apply, station = station,
        playing = default_track }
    local function tick()
        local track = state.playing
        if state.pending or not track or track == default_track or not track.group
            or not is_playing or not is_paused or is_paused() then return end
        if Time.unscaledTime - (state.startedAt or Time.unscaledTime) < 0.5 or is_playing() then return end
        if state.endedRequest == state.request then return end
        state.endedRequest = state.request
        local next_track = next_in_group(track)
        if next_track then select_track(state, next_track.id, true) end
    end

    return {
        tracks = catalog,
        playing = function() return state.playing.id end,
        status = function() return status(state) end,
        select = function(id) select_track(state, id, true) end,
        restore = function() restore(state) end,
        cancel = function() state.request = nil end,
        mode = playback_mode,
        set_mode = set_playback_mode,
        tick = tick,
    }
end

local function refresh(station)
    if current and current.station == station then return current end
    if current then
        local previous = current
        current = nil
        previous.request = nil
    end
    if not station or station.PlayerDeparting or not station.musicSource then return nil end
    local source = station.musicSource
    local state = {
        station = station,
        source = source,
        original_clip = source.clip,
        original_loop = source.loop,
        original_mute = source.mute,
        preference = station.Station.index == game.type("GoF2Remake.Data.KaamoClub").Station
            and "stationTrack" or ("stationTrack_" .. tostring(station.Station.index)),
        playing = default_track,
    }
    state.available = function() return current == state and level() == station and not station.PlayerDeparting end
    state.apply = function(clip)
        play(source, clip or state.original_clip, clip == nil and state.original_loop or false)
        state.applied = clip
        return true
    end
    current = state
    state.player = new_player(state.preference, state.available, state.apply, station,
        function() return source.isPlaying end,
        function() return Time.timeScale == 0 or station.MusicHeld == true end)
    state.player.restore()
    return state
end

game.on("lateUpdate", function()
    if Time.unscaledTime < next_check then return end
    next_check = Time.unscaledTime + 0.2
    local state = refresh(level())
    if state then state.player.tick() end
end)

game.on("stop", function()
    local state = current
    current = nil
    if not state then return end
    -- Unity may already have destroyed the scene objects when the script driver stops.
    pcall(function()
        if state.applied and level() == state.station and state.source.clip == state.applied then
            play(state.source, state.original_clip, state.original_loop)
        end
    end)
end)

KaamoMusic = {
    level = level,
    text = text,
    tracks = function()
        return refresh(level()) and catalog() or {}
    end,
    playing = function()
        return current and current.player.playing()
    end,
    status = function() return current and current.player.status() or "" end,
    select = function(id)
        local station = level()
        if not station or station.PlayerDeparting then return end
        local state = refresh(station)
        if state then state.player.select(id) end
    end,
    new_player = new_player,
    reload_custom = reload_custom,
    track_revision = function() return tostring(track_revision) end,
    mode = playback_mode,
    set_mode = set_playback_mode,
}
