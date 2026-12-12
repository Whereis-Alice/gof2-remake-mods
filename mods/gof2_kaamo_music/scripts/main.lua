local club = game.type("GoF2Remake.Data.KaamoClub")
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
local registered_tracks = {}
local library_revision = 0
local external_library_revision = ""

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
    library_revision = library_revision + 1
end

reload_custom()

local function reload_registered()
    local importer = KaamoMusicImport
    if not importer then return end
    local revision = importer.revision()
    if revision == external_library_revision then return end
    external_library_revision = revision
    for _, track in ipairs(registered_tracks) do by_id[track.id] = nil end
    registered_tracks = {}
    for _, external in ipairs(importer.tracks()) do
        local track = {
            id = external.id,
            external_id = external.external_id,
            library = external.library,
            zh = external.zh,
            en = external.en,
            caption = external.caption,
            group = external.group,
            external = true,
        }
        registered_tracks[#registered_tracks + 1] = track
        by_id[track.id] = track
    end
    library_revision = library_revision + 1
end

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
    reload_registered()
    -- Only the latest selection for this visit can complete an asynchronous load.
    if state.pending and state.pending.external and KaamoMusicImport then KaamoMusicImport.stop() end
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
        if state.external_track then
            state.apply_external(nil)
            state.external_track = nil
        end
        if not state.apply(clip) then
            state.error = text("无法播放：", "Could not play: ") .. label(track)
            return
        end
        state.playing = track
        if remember and game.config[state.preference] ~= id then
            game.config[state.preference] = id
            game.saveConfig()
        end
    end

    if track.external then
        local importer = KaamoMusicImport
        if not importer or not state.apply_external then
            state.error = text("外部曲库播放助手不可用", "External library playback is unavailable")
            return
        end
        state.pending = track
        importer.play(track.external_id, 0, function(ready)
            if state.request ~= request then return end
            if not state.available() then
                state.pending = nil
                importer.stop()
                return
            end
            state.pending = nil
            if not ready or not state.apply_external(track) then
                if state.external_track then state.apply_external(nil); state.external_track = nil end
                state.error = text("无法播放：", "Could not play: ") .. label(track)
                return
            end
            state.external_track = track
            state.playing = track
            state.error = nil
            if remember and game.config[state.preference] ~= id then
                game.config[state.preference] = id
                game.saveConfig()
            end
        end)
    elseif track.file then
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
    reload_registered()
    local result = {}
    local function collect(group)
        for _, track in ipairs(group) do
            result[#result + 1] = { id = track.id, label = track.caption or label(track),
                group = track.group and label(track.group), library = track.library }
        end
    end
    collect(tracks)
    collect(custom_tracks)
    collect(registered_tracks)
    return result
end

local function status(state)
    if not state then return "" end
    if state.pending then return text("正在加载：", "Loading: ") .. label(state.pending) end
    local playing = text("正在播放：", "Now playing: ") .. label(state.playing)
    if state.error then return state.error .. "\n" .. playing end
    return playing
end

local function restore(state)
    local saved = game.config[state.preference]
    if type(saved) == "string" and saved ~= default_track.id then select_track(state, saved, false) end
end

local function new_player(preference, available, apply, apply_external, sync_external, station)
    local state = { preference = preference, available = available, apply = apply, station = station,
        apply_external = apply_external, sync_external = sync_external, playing = default_track }
    return {
        tracks = catalog,
        playing = function() return state.playing.id end,
        status = function() return status(state) end,
        select = function(id) select_track(state, id, true) end,
        restore = function() restore(state) end,
        cancel = function() state.request = nil end,
        external_track = function() return state.external_track end,
        sync_external = function()
            if state.external_track and state.sync_external then state.sync_external() end
        end,
        external_lost = function()
            state.external_track = nil
            state.playing = default_track
            state.error = text("外部音乐已停止", "External track stopped")
        end,
    }
end

local function refresh(station)
    if current and current.station == station then return current end
    if current then
        local previous = current
        current = nil
        previous.request = nil
        if previous.player.external_track() and previous.apply_external then pcall(previous.apply_external, nil) end
        if KaamoMusicImport then pcall(KaamoMusicImport.stop) end
    end
    if not station or station.PlayerDeparting or not station.musicSource then return nil end
    local source = station.musicSource
    local state = {
        station = station,
        source = source,
        original_clip = source.clip,
        original_loop = source.loop,
        original_mute = source.mute,
        preference = "track",
        playing = default_track,
    }
    state.available = function() return current == state and level() == station and not station.PlayerDeparting end
    state.apply = function(clip)
        play(source, clip or state.original_clip, clip ~= nil or state.original_loop)
        state.applied = clip
        return true
    end
    state.apply_external = function(track)
        if not KaamoMusicImport then return false end
        if track then
            source.mute = true
            KaamoMusicImport.sync(false, Settings.MusicVolume * game.type("GoF2Remake.World.SpaceHooks").SceneMusic)
        else
            KaamoMusicImport.stop()
            source.mute = state.original_mute
        end
        return true
    end
    state.sync_external = function()
        if not state.player.external_track() or not KaamoMusicImport then return end
        if not KaamoMusicImport.active() then
            state.external_track = nil
            state.apply_external(nil)
            state.player.external_lost()
            return
        end
        local paused = Time.timeScale == 0 or state.station.MusicHeld == true
        local volume = Settings.MusicVolume * game.type("GoF2Remake.World.SpaceHooks").SceneMusic
        KaamoMusicImport.sync(paused, volume)
    end
    current = state
    state.player = new_player("track", state.available, state.apply, state.apply_external, state.sync_external, station)
    state.player.restore()
    return state
end

game.on("lateUpdate", function()
    if Time.unscaledTime < next_check then return end
    next_check = Time.unscaledTime + 0.2
    refresh(level())
    if current and current.player then current.player.sync_external() end
end)

game.on("stop", function()
    local state = current
    current = nil
    if not state then
        if KaamoMusicImport then pcall(KaamoMusicImport.stop) end
        return
    end
    -- Unity may already have destroyed the scene objects when the script driver stops.
    pcall(function()
        if state.player and state.player.external_track() and state.apply_external then
            state.apply_external(nil)
        elseif state.applied and level() == state.station and state.source.clip == state.applied then
            play(state.source, state.original_clip, state.original_loop)
        end
    end)
    if KaamoMusicImport then pcall(KaamoMusicImport.stop) end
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
    library_revision = function() reload_registered(); return tostring(library_revision) .. ":" .. tostring(external_library_revision) end,
}
