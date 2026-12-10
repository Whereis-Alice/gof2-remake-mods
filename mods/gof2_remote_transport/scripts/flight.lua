local cargo = RemoteTransport
local navigationClass = "GoF2Remake.Flight.Navigation"
local navigationTarget = game.type(navigationClass .. ".Target")
local navigationKind = game.type(navigationClass .. ".Kind")
local keyboard = game.type("UnityEngine.InputSystem.Keyboard")
local gamepad = game.type("UnityEngine.InputSystem.Gamepad")
local clock = game.type("UnityEngine.Time")
local vector = game.type("UnityEngine.Vector3")
local unityObject = game.type("UnityEngine.Object")
local starMapAssets = game.type("GoF2Remake.UI.StarMapAssets")
local uiSounds = game.type("GoF2Remake.UI.UiSounds")

local sendMarker = -709614
local active
local pulse

local function canUseLevel(level)
    return level and level.Player and level.LaunchCameraOver and not level.Cutscene and not level.DockedInOrbit
        and (not level.Health or not level.Health.Dead)
end

local function clearPulse()
    if not pulse then return end
    local old = pulse
    pulse = nil
    local ok, reason = pcall(function() unityObject.Destroy(old) end)
    if not ok then game.log("remote transport effect cleanup: " .. tostring(reason)) end
end

local function playPulse(level)
    if game.space() ~= level or not canUseLevel(level) then return end
    local assets = starMapAssets.Load()
    if not assets then return end

    clearPulse()
    local ship = level.Player.transform
    local position = ship:TransformPoint(vector.__new(0, 2.5, 14))
    local effect, duration = game.call("GoF2Remake.World.SystemJump", "SpawnKhadorFx", assets, position, ship.rotation)
    if effect then
        pulse = effect
        unityObject.Destroy(effect, math.max(0.1, (duration or 4000) / 1000))
        local transform = effect.transform
        transform:SetParent(ship, true)
        local scale = transform.localScale
        transform.localScale = vector.__new(scale.x * 0.24, scale.y * 0.24, scale.z * 0.24)
    end
    if assets.khadorDrive then uiSounds.Play(assets.khadorDrive, 0.52) end
end

local function restorePause(context)
    if active ~= context then return end
    active = nil
    local ok, reason = pcall(game.call, context.pause, "Close")
    if not ok then game.log("remote transport pause: " .. tostring(reason)) end
end

local function closePicker()
    local context = active
    if not context then return end
    if context.picker then
        local ok, reason = pcall(context.picker.close)
        if not ok then
            game.log("remote transport close: " .. tostring(reason))
            if context.picker.element then pcall(game.call, context.picker.element, "RemoveFromHierarchy") end
        end
    end
    restorePause(context)
end

local function openPicker(hud, level)
    if active then return end
    local context = { hud = hud, level = level, frame = clock.frameCount }
    local succeeded, handle, reason = pcall(function()
        local root = game.field(hud, "root")
        local pause = game.field(hud, "pauseMenu")
        if not root or not pause or not RemoteTransportPicker then
            return nil, cargo.text("飞行界面尚未就绪。", "The flight interface is not ready.")
        end
        if pause.IsOpen then
            return nil, cargo.text("请先关闭当前的飞行菜单。", "Close the current flight menu first.")
        end

        context.root, context.pause = root, pause
        active = context
        game.call(hud, "OpenPause")
        if not pause.IsOpen then
            return nil, cargo.text("当前无法暂停飞行，请稍后再试。", "Flight cannot be paused right now. Try again when in control.")
        end
        game.call(game.field(pause, "backdrop"), "RemoveFromClassList", "pause-backdrop--shown")
        return RemoteTransportPicker.open(root, "send", function()
            restorePause(context)
        end, function(result)
            game.message(result.message)
            local ok, effectReason = pcall(playPulse, level)
            if not ok then game.log("remote transport effect: " .. tostring(effectReason)) end
        end)
    end)
    if succeeded and handle then
        context.picker = handle
        return
    end

    restorePause(context)
    if succeeded then
        if reason then game.message(reason) end
    else
        game.log("remote transport open: " .. tostring(handle))
        game.message(cargo.text("无法打开远程运输界面。", "The remote transport panel could not be opened."))
    end
end

local function pressed(control)
    return control and control.wasPressedThisFrame
end

local function held(control)
    return control and control.isPressed
end

game.patch(navigationClass, "MenuEntries", function(original, nav, actions)
    local list = original(nav, actions)
    if actions and not active and cargo.eligible("send") then
        local level = game.space()
        if canUseLevel(level) and level.Navigation == nav then
            local entry = navigationTarget.__new()
            entry.kind = navigationKind.Device
            entry.device = sendMarker
            entry.name = cargo.text("远程寄存 · 卡莫 VIP", "Remote Send · Kaamo VIP")
            list:Add(entry)
        end
    end
    return list
end, "bool")

game.patch("GoF2Remake.UI.FlightHud", "ChooseMenuTarget", function(original, hud, target)
    if not target or target.device ~= sendMarker then
        return original(hud, target)
    end

    -- The normal selection closes both the native menu and its time hold.
    -- A nil target leaves the ship's orders alone.
    original(hud, nil)
    local eligible, reason = cargo.eligible("send")
    if not eligible then
        if reason then game.message(reason) end
        return
    end
    local level = game.space()
    if canUseLevel(level) then
        openPicker(hud, level)
    else
        game.message(cargo.text("当前无法打开远程运输界面。", "The remote transport panel is unavailable right now."))
    end
end, "Navigation.Target")

game.patch(navigationClass, "ApplyTimeScale", function(original, nav)
    original(nav)
    local context = active
    if context and nav == context.level.Navigation and nav.PauseMenuOpen then
        -- Match the action menu: hold the world and sound effects while the music continues.
        game.setField(navigationClass, "MusicPaused", false)
    end
end)

game.patch("GoF2Remake.UI.PauseMenu", "Tick", function(original, pause)
    local context = active
    if not context or context.pause ~= pause then return original(pause) end
    if clock.frameCount <= context.frame then return end
    local picker = context.picker
    if not picker then return end

    local keys = keyboard.current
    local pad = gamepad.current
    if (keys and pressed(keys.escapeKey)) or (pad and (pressed(pad.buttonEast) or pressed(pad.startButton))) then
        if picker.back then picker.back() else closePicker() end
        return
    end

    local enter = keys and keys.enterKey
    local numEnter = keys and keys.numpadEnterKey
    local confirm = pad and pad.buttonSouth
    if not context.inputReady then
        context.inputReady = not (held(enter) or held(numEnter) or held(confirm))
        return
    end

    local typing = picker.typing and picker.typing()
    local dpad = pad and pad.dpad
    if picker.navigate then
        if pressed(dpad and dpad.up) or (not typing and pressed(keys and keys.upArrowKey)) then
            picker.navigate(-1)
        elseif pressed(dpad and dpad.down) or (not typing and pressed(keys and keys.downArrowKey)) then
            picker.navigate(1)
        end
    end
    if picker.navigate_side then
        local left = pressed(dpad and dpad.left) or (not typing and pressed(keys and keys.leftArrowKey))
        local right = pressed(dpad and dpad.right) or (not typing and pressed(keys and keys.rightArrowKey))
        if left or right then picker.navigate_side(left and -1 or 1) end
    end
    if picker.scroll_details then
        local stick = pad and pad.rightStick
        local up = pressed(stick and stick.up) or (not typing and pressed(keys and keys.pageUpKey))
        local down = pressed(stick and stick.down) or (not typing and pressed(keys and keys.pageDownKey))
        if up or down then picker.scroll_details(up and -1 or 1) end
    end
    if picker.activate and not typing and (pressed(enter) or pressed(numEnter) or pressed(confirm)) then
        picker.activate()
    end
end)

game.on("lateUpdate", function()
    local context = active
    if not context then return end
    local picker = context.picker
    -- Reading VisualElement.panel would marshal Unity's internal RuntimePanel,
    -- which isn't a usable Lua type. Track supported element references instead.
    if not context.pause.IsOpen or game.space() ~= context.level or not canUseLevel(context.level) or not cargo.eligible("send")
        or game.field(context.hud, "root") ~= context.root
        or (picker and picker.element and not context.root:Contains(picker.element)) then
        closePicker()
    end
end)

game.on("scene", function()
    closePicker()
    clearPulse()
end)

game.on("stop", function()
    closePicker()
    clearPulse()
end)
