local music = KaamoFlightMusic
local picker = KaamoMusicPicker
local navigation = "GoF2Remake.Flight.Navigation"
local hud_type = "GoF2Remake.UI.FlightHud"
local target_type = game.type(navigation .. ".Target")
local kind = game.type(navigation .. ".Kind")
local keyboard = game.type("UnityEngine.InputSystem.Keyboard")
local gamepad = game.type("UnityEngine.InputSystem.Gamepad")

local jukebox_action = -734218
local active

local function title()
    return music.text("舰载音响", "Ship Stereo")
end

local function selectable_level()
    local level = music.level()
    local docking = level and level.Docking
    if level and level.LaunchCameraOver and not (docking and docking.IsDocked) then return level end
end

local function finish(context)
    if active ~= context then return end
    active = nil
    pcall(game.call, context.pause, "Close")
end

local function close()
    local context = active
    if not context then return end
    if context.view then pcall(context.view.close) end
    finish(context)
end

local function open(hud, level)
    local root = game.field(hud, "root")
    local pause = game.field(hud, "pauseMenu")
    if active or not root or root.resourcesReleased or not pause or pause.IsOpen then return end

    local context = { hud = hud, level = level, root = root, pause = pause, frame = Time.frameCount }
    active = context
    local ok, view = pcall(function()
        game.call(hud, "OpenPause")
        if not pause.IsOpen then return end
        local backdrop = game.field(pause, "backdrop")
        backdrop:RemoveFromClassList("pause-backdrop--shown")
        return picker.open(root, music, {
            flight = true,
            title = title(),
            on_close = function() finish(context) end,
            sound = function() game.call(hud, "PlayButton", false) end,
        })
    end)
    if ok and view then
        context.view = view
        return
    end
    finish(context)
    if not ok then game.log("Flight jukebox: " .. tostring(view)) end
    game.message(music.text("暂时无法打开舰载音响。", "The ship stereo is unavailable right now."))
end

local function pressed(key)
    return key and key.wasPressedThisFrame
end

local function held(key)
    return key and key.isPressed
end

game.patch(navigation, "MenuEntries", function(original, nav, actions)
    local entries = original(nav, actions)
    if actions then
        local level = selectable_level()
        if level and level.Navigation == nav then
            local target = target_type.__new()
            target.kind = kind.Device
            target.device = jukebox_action
            target.name = title()
            entries:Add(target)
        end
    end
    return entries
end, "bool")

game.patch(hud_type, "ChooseMenuTarget", function(original, hud, target)
    if not target or target.device ~= jukebox_action or target.kind ~= kind.Device then
        return original(hud, target)
    end
    original(hud, nil)
    local level = selectable_level()
    if level and game.field(hud, "level") == level then open(hud, level) end
end, "Navigation.Target")

game.patch(navigation, "ApplyTimeScale", function(original, nav)
    original(nav)
    if active and active.level.Navigation == nav and nav.PauseMenuOpen then
        -- The selection pauses flight controls and sound effects like the action menu.
        game.setField(navigation, "MusicPaused", false)
    end
end)

game.patch("GoF2Remake.UI.PauseMenu", "Tick", function(original, pause)
    local context = active
    if not context or context.pause ~= pause then return original(pause) end
    if not context.view or Time.frameCount <= context.frame then return end

    local keys, pad = keyboard.current, gamepad.current
    if pressed(keys and keys.escapeKey) or (pad and (pressed(pad.buttonEast) or pressed(pad.startButton))) then
        close()
        return
    end

    local enter, num_enter = keys and keys.enterKey, keys and keys.numpadEnterKey
    local south, west = pad and pad.buttonSouth, pad and pad.buttonWest
    if not context.input_ready then
        context.input_ready = not (held(enter) or held(num_enter) or held(south) or held(west))
        return
    end

    if context.view.typing and context.view.typing() then return end
    local dpad = pad and pad.dpad
    if (keys and (pressed(keys.upArrowKey) or pressed(keys.wKey))) or pressed(dpad and dpad.up) then
        context.view.step(-1)
    elseif (keys and (pressed(keys.downArrowKey) or pressed(keys.sKey))) or pressed(dpad and dpad.down) then
        context.view.step(1)
    elseif (keys and pressed(keys.leftArrowKey)) or pressed(dpad and dpad.left) then
        context.view.categoryStep(-1)
    elseif (keys and pressed(keys.rightArrowKey)) or pressed(dpad and dpad.right) then
        context.view.categoryStep(1)
    end
    if pressed(enter) or pressed(num_enter) or pressed(south) or pressed(west) then context.view.activate() end
end)

game.on("lateUpdate", function()
    local context = active
    if not context then return end
    local view = context.view
    local story = game.field(context.hud, "storyDialogue")
    if not context.pause.IsOpen or selectable_level() ~= context.level
        or context.root.resourcesReleased or game.field(context.hud, "root") ~= context.root
        or (story and story.IsOpen)
        or (view and not context.root:Contains(view.element)) then
        close()
    elseif view then
        view.refresh()
    end
end)

game.on("scene", close)
game.on("stop", close)
