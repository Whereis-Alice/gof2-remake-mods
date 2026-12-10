local transport = RemoteTransport
local Button = game.type("UnityEngine.UIElements.Button")
local Label = game.type("UnityEngine.UIElements.Label")
local VisualElement = game.type("UnityEngine.UIElements.VisualElement")
local PickingMode = game.type("UnityEngine.UIElements.PickingMode")
local Keyboard = game.type("UnityEngine.InputSystem.Keyboard")
local Gamepad = game.type("UnityEngine.InputSystem.Gamepad")
local TextFieldKeys = game.type("GoF2Remake.UI.TextFieldKeys")
local hangar_class = "GoF2Remake.UI.HangarWindow"
local transparent = "#00000000"

local toolbar
local modal

local function menu_available(menu)
    local info = menu.InfoWindow
    return not menu.IsDialogOpen and not (info and info.IsOpen) and not game.field(menu, "SystemMenuOpen")
end

local function close_picker()
    local current = modal
    modal = nil
    if current then current.picker.close() end
end

local function remove_toolbar()
    if not toolbar then return end
    for _, handle in ipairs(toolbar.handles) do game.off(handle) end
    toolbar.element:RemoveFromHierarchy()
    toolbar = nil
end

local function open_picker(hangar, direction)
    if modal or not hangar.IsOpen or not transport.docked() then return end
    local menu = game.field(hangar, "menu")
    local root = game.field(menu, "root")
    if not root or not menu_available(menu) then return end

    local allowed, reason = transport.eligible(direction)
    if not allowed then
        if reason then menu:ShowToast(reason, false) end
        return
    end

    if not RemoteTransportPicker then return end
    local current = { hangar = hangar, menu = menu, root = root, direction = direction, ready = false }
    local opened, picker, failure = pcall(RemoteTransportPicker.open, root, direction, function()
        if modal == current then modal = nil end
    end, function(result)
        menu:CargoChanged()
        menu:ShowToast(result.message, false)
    end)
    if not opened then
        game.log("Remote transport hangar panel: " .. tostring(picker))
        menu:ShowToast(transport.text("无法打开货物清单。", "The cargo list could not be opened."), false)
        return
    end
    if not picker then
        if failure then menu:ShowToast(failure, false) end
        return
    end
    current.picker = picker
    modal = current
end

local function create_button(hangar, direction, handles, hint)
    local outgoing = direction == "send"
    local title = outgoing and transport.text("远程寄存", "Remote Send") or transport.text("远程取回", "Remote Retrieve")
    local button = Button.__new(function() open_picker(hangar, direction) end)
    button.name = "remote-transport-" .. direction
    button.text = ""
    button.tooltip = outgoing and transport.text("把货物送往卡莫仓库", "Send cargo to Kaamo storage")
        or transport.text("从卡莫仓库取回货物", "Retrieve cargo from Kaamo storage")
    button:AddToClassList("station-button")
    button:AddToClassList("gof-semibold")
    game.style(button, {
        width = 56, minWidth = 56, minHeight = 43, flexShrink = 0, marginTop = 0, marginBottom = 0,
        marginLeft = 4, marginRight = 4, paddingLeft = 0, paddingRight = 0, fontSize = 24,
        color = outgoing and "#ffba68" or "#79dfff", backgroundColor = transparent,
        backgroundImage = "None", unityTextAlign = "MiddleCenter",
        alignItems = "Center", justifyContent = "Center",
        borderTopWidth = 1, borderBottomWidth = 2, borderLeftWidth = 1, borderRightWidth = 1,
    })

    local loaded, texture = pcall(game.texture, "icons/" .. direction .. ".png")
    if loaded and texture then
        local icon = VisualElement.__new()
        icon.name = button.name .. "-icon"
        icon.pickingMode = PickingMode.Ignore
        game.style(icon, { width = 32, height = 32, flexShrink = 0, backgroundImage = texture,
            unityBackgroundScaleMode = "ScaleToFit" })
        button:Add(icon)
    else
        button.text = outgoing and "↑" or "↓"
    end

    local hovered, focused = false, false
    local function update_highlight()
        local edge = hovered and "#4892ad80" or transparent
        game.style(button, { borderTopColor = edge, borderLeftColor = edge, borderRightColor = edge,
            borderBottomColor = focused and "#ffb353" or edge })
        local caption = hint.hovered or hint.focused
        hint.label.text = caption or ""
        game.style(hint.label, { display = caption and "Flex" or "None" })
    end
    handles[#handles + 1] = game.uiEvent(button, "PointerEnterEvent", function()
        hovered = true
        hint.hovered = title
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "PointerLeaveEvent", function()
        hovered = false
        if hint.hovered == title then hint.hovered = nil end
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "FocusInEvent", function()
        focused = true
        hint.focused = title
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "FocusOutEvent", function()
        focused = false
        if hint.focused == title then hint.focused = nil end
        update_highlight()
    end)
    update_highlight()
    return button
end

local function sync_toolbar(hangar)
    if not hangar.IsOpen or not transport.docked() or not transport.eligible("receive") then
        if toolbar and toolbar.hangar == hangar then remove_toolbar() end
        return
    end

    local cargo = game.field(hangar, "cargoLabel")
    local footer = cargo and cargo.parent
    if not footer then return end
    if not toolbar or toolbar.hangar ~= hangar or toolbar.element.parent ~= footer then
        remove_toolbar()
        local bar = VisualElement.__new()
        bar.name = "remote-transport-toolbar"
        game.style(bar, { flexDirection = "row", flexWrap = "wrap", justifyContent = "Center",
            alignItems = "Center", flexShrink = 1 })
        local loaded, icon = pcall(game.field, hangar_class, "VipIcon")
        if loaded and icon then
            local badge = VisualElement.__new()
            badge.pickingMode = PickingMode.Ignore
            game.style(badge, { width = 31, height = 31, marginRight = 5, backgroundImage = icon,
                unityBackgroundScaleMode = "ScaleToFit" })
            bar:Add(badge)
        end
        local member = Label.__new(transport.text("卡莫 VIP", "Kaamo VIP"))
        member.pickingMode = PickingMode.Ignore
        member:AddToClassList("gof-semibold")
        game.style(member, { color = "#ffb353", fontSize = 17, marginRight = 6 })
        bar:Add(member)

        local caption = Label.__new("")
        caption.name = "remote-transport-hint"
        caption.pickingMode = PickingMode.Ignore
        caption:AddToClassList("gof-semibold")
        game.style(caption, { position = "Absolute", bottom = "100%", left = 0, right = 0, marginBottom = 5,
            display = "None", unityTextAlign = "MiddleCenter", fontSize = 17, color = "#edfbff",
            backgroundColor = "#06131df5", paddingTop = 5, paddingBottom = 5,
            borderBottomWidth = 1, borderBottomColor = "#31637b" })
        local hint = { label = caption }
        local handles = {}
        local send = create_button(hangar, "send", handles, hint)
        local receive = create_button(hangar, "receive", handles, hint)
        bar:Add(send)
        bar:Add(receive)
        bar:Add(caption)
        footer:Insert(footer:IndexOf(cargo) + 1, bar)
        toolbar = { element = bar, hangar = hangar, send = send, receive = receive, handles = handles }
    end
end

local function pressed(control)
    return control and control.wasPressedThisFrame
end

local function held(control)
    return control and control.isPressed
end

local function toolbar_input(menu)
    local current = toolbar
    if not current or not current.hangar.IsOpen or game.field(current.hangar, "menu") ~= menu
        or not menu_available(menu) then return false end
    local root = game.field(menu, "root")
    if not root then return false end
    local ok, focus = pcall(function()
        local controller = game.field(root, "focusController")
        return controller and game.field(controller, "focusedElement")
    end)
    if not ok or (focus and TextFieldKeys.InTextField(focus)) then return false end

    local kb, pad = Keyboard.current, Gamepad.current
    local tab = pressed(kb and kb.tabKey) or pressed(kb and kb.vKey)
    local stick = pressed(pad and pad.leftStickButton) and not current.hangar.SearchTab
    local focused_send = focus == current.send
    local focused_receive = focus == current.receive
    if tab or stick then
        if not focused_send and not focused_receive then
            current.send:Focus()
        elseif focused_send then
            current.receive:Focus()
        elseif focus then
            focus:Blur()
        end
        return true
    end
    if not focused_send and not focused_receive then return false end

    if pressed(kb and kb.enterKey) or pressed(kb and kb.numpadEnterKey) or pressed(pad and pad.buttonSouth) then
        open_picker(current.hangar, focused_send and "send" or "receive")
        return true
    end
    return false
end

local function picker_input(current)
    local picker = current.picker
    local kb, pad = Keyboard.current, Gamepad.current
    if pressed(kb and kb.escapeKey) or pressed(pad and pad.buttonEast) then
        local back = picker.back or picker.close
        back()
        return
    end

    local enter = kb and kb.enterKey
    local num_enter = kb and kb.numpadEnterKey
    local confirm = pad and pad.buttonSouth
    if not current.ready then
        current.ready = not (held(enter) or held(num_enter) or held(confirm))
        return
    end
    local typing = picker.typing and picker.typing()
    local dpad = pad and pad.dpad
    if picker.navigate then
        if pressed(dpad and dpad.up) or (not typing and pressed(kb and kb.upArrowKey)) then
            picker.navigate(-1)
        elseif pressed(dpad and dpad.down) or (not typing and pressed(kb and kb.downArrowKey)) then
            picker.navigate(1)
        end
    end
    if picker.navigate_side then
        local left = pressed(dpad and dpad.left) or (not typing and pressed(kb and kb.leftArrowKey))
        local right = pressed(dpad and dpad.right) or (not typing and pressed(kb and kb.rightArrowKey))
        if left or right then picker.navigate_side(left and -1 or 1) end
    end
    if picker.scroll_details then
        local stick = pad and pad.rightStick
        local up = pressed(stick and stick.up) or (not typing and pressed(kb and kb.pageUpKey))
        local down = pressed(stick and stick.down) or (not typing and pressed(kb and kb.pageDownKey))
        if up or down then picker.scroll_details(up and -1 or 1) end
    end
    if picker.activate and not typing and (pressed(enter) or pressed(num_enter) or pressed(confirm)) then
        picker.activate()
    end
end

game.patch(hangar_class, "Rebuild", function(original, hangar)
    original(hangar)
    sync_toolbar(hangar)
end)

game.patch(hangar_class, "Close", function(original, hangar)
    if modal and modal.hangar == hangar then close_picker() end
    if toolbar and toolbar.hangar == hangar then remove_toolbar() end
    original(hangar)
end)

game.patch("GoF2Remake.UI.StationMenu", "Update", function(original, menu)
    local current = modal
    if current and current.menu == menu then
        local is_open = current.picker.isOpen
        if not current.hangar.IsOpen or game.field(menu, "root") ~= current.root
            or (is_open and not is_open()) or not transport.docked() or not transport.eligible(current.direction) then
            close_picker()
        else
            -- The hangar polls Enter, arrows and controller buttons for trading.
            -- While the picker is open, give those presses to it exclusively.
            picker_input(current)
            return
        end
    end
    if toolbar_input(menu) then return end
    original(menu)
end)

game.patch("GoF2Remake.UI.StationMenu", "OnDestroy", function(original, menu)
    if modal and modal.menu == menu then close_picker() end
    if toolbar and game.field(toolbar.hangar, "menu") == menu then remove_toolbar() end
    original(menu)
end)

local function reset()
    close_picker()
    remove_toolbar()
end

game.on("scene", reset)
game.on("stop", reset)
