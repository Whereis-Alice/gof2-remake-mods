local music = KaamoMusic
local settings = game.type("GoF2Remake.Data.Settings")
local navigation = game.type("GoF2Remake.Flight.Navigation")
local space_hooks = game.type("GoF2Remake.World.SpaceHooks")
local unity_object = game.type("UnityEngine.Object")
local current
local next_check = 0

local function flight_level()
    if game.multiplayer() ~= "none" then return nil end
    local level = game.space()
    if level and level.Player and level.Navigation and level.Traffic and not level.Traffic.MenuBackdrop and not level.DockedInOrbit
        and not (level.Health and level.Health.Dead) then return level end
end

local function in_control(level)
    return level and level.LaunchCameraOver and not level.Cutscene and not level.Traffic.MusicMuted
end

local function available_level()
    local level = flight_level()
    if in_control(level) and not level.Navigation.Jumping then return level end
end

local function unmute_native(state)
    if not state.muted then return end
    state.muted = false
    state.native.mute = state.native_mute
end

local function release_audio(state)
    -- A scene shutdown may have already destroyed one or both Unity sources.
    pcall(unmute_native, state)
    local source = state.source
    state.source = nil
    if source then
        pcall(function() source:Stop() end)
        pcall(function() unity_object.Destroy(source) end)
    end
end

local function sync_audio(state)
    local source = state.source
    if not source then return end
    local override = in_control(state.level)
    if override and not state.muted then
        state.native_mute = state.native.mute
        state.native.mute = true
        state.muted = true
    elseif not override then
        unmute_native(state)
    end

    source.volume = settings.MusicVolume * space_hooks.SceneMusic
    local paused = not override or navigation.MusicPaused
    if paused == state.paused then return end
    state.paused = paused
    if paused then source:Pause() else source:UnPause() end
end

local function apply_track(state, clip)
    if not clip then
        release_audio(state)
        return true
    end
    local source = state.source
    if not source then
        source = game.addComponent(state.traffic.gameObject, "UnityEngine.AudioSource")
        if not source then return false end
        source.playOnAwake = false
        source.loop = true
        source.spatialBlend = 0
        source.ignoreListenerPause = true
        state.source = source
    end
    if source.clip ~= clip then
        source:Stop()
        source.clip = clip
        source.volume = settings.MusicVolume * space_hooks.SceneMusic
        source:Play()
        state.paused = false
    end
    sync_audio(state)
    return true
end

local function clear()
    local state = current
    if not state then return end
    current = nil
    state.player.cancel()
    if state.player and state.player.external_track() and state.apply_external then pcall(state.apply_external, nil) end
    if KaamoMusicImport then pcall(KaamoMusicImport.stop) end
    release_audio(state)
end

local function refresh(level)
    if current and current.level == level and current.traffic == level.Traffic then return current end
    clear()
    if not level then return nil end
    local traffic = level.Traffic
    local source = game.field(traffic, "music")
    if not source then return nil end
    local state = { level = level, traffic = traffic, native = source }
    local function apply_external(track)
        if not KaamoMusicImport then return false end
        if track then
            if state.source then
                local source = state.source
                state.source = nil
                pcall(function() source:Stop() end)
                pcall(function() unity_object.Destroy(source) end)
            end
            if not state.muted then
                state.native_mute = state.native.mute
                state.native.mute = true
                state.muted = true
            end
            KaamoMusicImport.sync(navigation.MusicPaused, settings.MusicVolume * space_hooks.SceneMusic)
        else
            KaamoMusicImport.stop()
            unmute_native(state)
        end
        return true
    end

    local function sync_external()
        if not state.player.external_track() or not KaamoMusicImport then return end
        if not KaamoMusicImport.active() then
            apply_external(nil)
            state.player.external_lost()
            return
        end
        local override = in_control(level)
        if override and not state.muted then
            state.native_mute = state.native.mute
            state.native.mute = true
            state.muted = true
        elseif not override then
            unmute_native(state)
        end
        KaamoMusicImport.sync(not override or navigation.MusicPaused,
            settings.MusicVolume * space_hooks.SceneMusic)
    end

    state.player = music.new_player("flightTrack", function()
        return current == state and flight_level() == level and state.traffic == level.Traffic
    end, function(clip) return apply_track(state, clip) end, apply_external, sync_external, level)
    current = state
    state.player.restore()
    return state
end

game.on("lateUpdate", function()
    if not (current and current.source) then
        if Time.unscaledTime < next_check then return end
        next_check = Time.unscaledTime + 0.2
        local saved = game.config.flightTrack
        if not current and (not saved or saved == "default") then return end
    end
    local state = refresh(flight_level())
    if state then
        if state.sync_external then state.sync_external() end
        if state.source then sync_audio(state) end
    end
end)

game.on("scene", clear)
game.on("gameLoaded", clear)
game.on("stop", clear)

KaamoFlightMusic = {
    level = available_level,
    text = music.text,
    tracks = function()
        local level = available_level()
        if not level then return {} end
        local state = refresh(level)
        return state and state.player.tracks() or {}
    end,
    playing = function() return current and current.player.playing() end,
    status = function() return current and current.player.status() or "" end,
    select = function(id)
        local level = available_level()
        if not level then return end
        local state = refresh(level)
        if state then state.player.select(id) end
    end,
}
