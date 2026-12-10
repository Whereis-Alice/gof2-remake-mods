local phase = PhaseCargo
local Button = game.type("UnityEngine.UIElements.Button")
local Label = game.type("UnityEngine.UIElements.Label")
local VisualElement = game.type("UnityEngine.UIElements.VisualElement")
local PickingMode = game.type("UnityEngine.UIElements.PickingMode")
local Keyboard = game.type("UnityEngine.InputSystem.Keyboard")
local Gamepad = game.type("UnityEngine.InputSystem.Gamepad")
local TextFieldKeys = game.type("GoF2Remake.UI.TextFieldKeys")
local ItemInfo = game.type("GoF2Remake.UI.ItemInfo")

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
    if modal or not hangar.IsOpen or not phase.docked() then return end
    local menu = game.field(hangar, "menu")
    local root = game.field(menu, "root")
    if not root or not menu_available(menu) then return end

    local allowed, reason = phase.eligible(direction)
    if not allowed then
        if reason then menu:ShowToast(reason, false) end
        return
    end

    if not PhaseCargoPicker then return end
    local current = { hangar = hangar, menu = menu, root = root, direction = direction, ready = false }
    local opened, picker, failure = pcall(PhaseCargoPicker.open, root, direction, function()
        if modal == current then modal = nil end
    end, function(result)
        menu:CargoChanged()
        menu:ShowToast(result.message, false)
    end)
    if not opened then
        game.log("Phase cargo hangar panel: " .. tostring(picker))
        menu:ShowToast(phase.text("无法打开货物清单。", "The cargo list could not be opened."), false)
        return
    end
    if not picker then
        if failure then menu:ShowToast(failure, false) end
        return
    end
    current.picker = picker
    modal = current
end

local function create_button(hangar, direction, handles)
    local outgoing = direction == "send"
    local item = phase.item_id(direction)
    local button = Button.__new(function() open_picker(hangar, direction) end)
    button.name = "phase-cargo-" .. direction
    button:AddToClassList("list-row")
    button:AddToClassList("list-row--mounted")
    game.style(button, {
        width = 108, height = 54, marginTop = 0, marginBottom = 0,
        marginLeft = 5, marginRight = 5, paddingLeft = 3, paddingRight = 3,
        paddingTop = 0, paddingBottom = 0, borderRightWidth = 0, borderTopWidth = 0,
        borderBottomWidth = 0, borderTopLeftRadius = 0, borderTopRightRadius = 0,
        borderBottomLeftRadius = 0, borderBottomRightRadius = 0, justifyContent = "center",
    })

    local icon = VisualElement.__new()
    icon.name = button.name .. "-icon"
    icon.pickingMode = PickingMode.Ignore
    icon:AddToClassList("row-icon")
    game.style(icon, { width = 95, height = 47, backgroundImage = item and ItemInfo.ItemIcon(item) or nil })
    button:Add(icon)

    local marker = Label.__new(outgoing and "↑" or "↓")
    marker.pickingMode = PickingMode.Ignore
    marker:AddToClassList("gof-semibold")
    game.style(marker, {
        position = "absolute", right = 3, bottom = 3, width = 20, height = 19,
        marginLeft = 0, marginRight = 0, marginTop = 0, marginBottom = 0,
        unityTextAlign = "middlecenter", fontSize = 15,
        color = outgoing and "#FFC36B" or "#A3EEFF", backgroundColor = "#040A12E6",
    })
    button:Add(marker)

    local caption = Label.__new(outgoing and phase.text("相位寄存 · 盲点", "Send cargo · Blind Spot")
        or phase.text("相位取回 · 回声", "Retrieve cargo · Echo"))
    button.tooltip = caption.text
    caption.pickingMode = PickingMode.Ignore
    caption:AddToClassList("footer-cargo")
    caption:AddToClassList("gof-semibold")
    game.style(caption, {
        position = "absolute", bottom = 58, left = -72, width = 246, display = "none",
        color = "#EBFAFF", backgroundColor = "#040A12F5", fontSize = 18,
        paddingTop = 5, paddingBottom = 5, borderTopWidth = 1, borderRightWidth = 1,
        borderBottomWidth = 1, borderLeftWidth = 2,
    })
    button:Add(caption)

    local hovered, focused = false, false
    local function update_highlight()
        button:EnableInClassList("list-row--selected", focused)
        game.style(caption, { display = (hovered or focused) and "flex" or "none" })
    end
    handles[#handles + 1] = game.uiEvent(button, "PointerEnterEvent", function()
        hovered = true
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "PointerLeaveEvent", function()
        hovered = false
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "FocusInEvent", function()
        focused = true
        update_highlight()
    end)
    handles[#handles + 1] = game.uiEvent(button, "FocusOutEvent", function()
        focused = false
        update_highlight()
    end)
    return button
end

local function sync_toolbar(hangar)
    local docked = hangar.IsOpen and phase.docked()
    local show_send = docked and phase.eligible("send")
    local show_receive = docked and phase.eligible("receive")
    if not show_send and not show_receive then
        if toolbar and toolbar.hangar == hangar then remove_toolbar() end
        return
    end

    local cargo = game.field(hangar, "cargoLabel")
    local footer = cargo and cargo.parent
    if not footer then return end
    if not toolbar or toolbar.hangar ~= hangar or toolbar.element.parent ~= footer then
        remove_toolbar()
        local bar = VisualElement.__new()
        bar.name = "phase-cargo-toolbar"
        game.style(bar, { flexDirection = "row", flexWrap = "wrap", justifyContent = "center", flexShrink = 1 })
        local handles = {}
        local send = create_button(hangar, "send", handles)
        local receive = create_button(hangar, "receive", handles)
        bar:Add(send)
        bar:Add(receive)
        footer:Insert(footer:IndexOf(cargo) + 1, bar)
        toolbar = { element = bar, hangar = hangar, send = send, receive = receive, handles = handles }
    end
    game.style(toolbar.send, { display = show_send and "flex" or "none" })
    game.style(toolbar.receive, { display = show_receive and "flex" or "none" })
    toolbar.show_send, toolbar.show_receive = show_send, show_receive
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
    local tab = pressed(kb and kb.tabKey)
    local stick = pressed(pad and pad.leftStickButton) and not current.hangar.SearchTab
    local focused_send = current.show_send and focus == current.send
    local focused_receive = current.show_receive and focus == current.receive
    if tab or stick then
        if not focused_send and not focused_receive then
            local first = current.show_send and current.send or current.receive
            first:Focus()
        elseif focused_send and current.show_receive then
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

game.patch("GoF2Remake.UI.HangarWindow", "Rebuild", function(original, hangar)
    original(hangar)
    sync_toolbar(hangar)
end)

game.patch("GoF2Remake.UI.HangarWindow", "Close", function(original, hangar)
    if modal and modal.hangar == hangar then close_picker() end
    if toolbar and toolbar.hangar == hangar then remove_toolbar() end
    original(hangar)
end)

game.patch("GoF2Remake.UI.StationMenu", "Update", function(original, menu)
    local current = modal
    if current and current.menu == menu then
        local is_open = current.picker.isOpen
        if not current.hangar.IsOpen or game.field(menu, "root") ~= current.root
            or (is_open and not is_open()) or not phase.docked() or not phase.eligible(current.direction) then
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
