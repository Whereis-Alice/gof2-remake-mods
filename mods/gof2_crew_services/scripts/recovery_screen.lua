local Button = game.type("UnityEngine.UIElements.Button")
local Crew = game.type("GoF2Remake.Data.Crew")
local GameNames = game.type("GoF2Remake.Data.GameNames")
local Localization = game.type("GoF2Remake.Data.Localization")
local NetSession = game.type("GoF2Remake.Data.NetSession")
local Session = game.type("GoF2Remake.Data.Session")
local screenType = "GoF2Remake.UI.CrewScreen"
local menuType = "GoF2Remake.UI.StationMenu"

local current

local function text(zh, en)
    return Localization.Language:sub(1, 2) == "zh" and zh or en
end

local function available()
    return CrewRecovery and Crew.Enabled and not NetSession.Active and not NetSession.SessionGame
end

local function status(member)
    return member and available() and CrewRecovery.status(member)
end

local function statusText(state)
    if state == "missing" then return text("待救援", "Awaiting rescue") end
    return text("待整备", "Awaiting refit")
end

local function display(element, visible)
    game.style(element, { display = visible and "flex" or "none" })
end

local function contains(root, element)
    return root and not root.resourcesReleased and element and not element.resourcesReleased and root:Contains(element)
end

local function ownsRoot(view)
    return view.root and not view.root.resourcesReleased and game.field(view.menu, "root") == view.root
end

local function live(view)
    return ownsRoot(view) and contains(view.root, view.actions) and contains(view.root, view.repair)
        and view.repair.parent == view.actions
end

local function updateLabel(labels, label, value)
    labels[#labels + 1] = { label = label, original = label.text, applied = value }
    label.text = value
end

local function restoreLabels(labels, root)
    for _, item in ipairs(labels) do
        if contains(root, item.label) and item.label.text == item.applied then
            item.label.text = item.original
        end
    end
end

local function restoreCard(view)
    restoreLabels(view.cardLabels, view.root)
    view.cardLabels = {}
    for button, enabled in pairs(view.nativeButtons) do
        if contains(view.root, button) then
            display(button, true)
            button:SetEnabled(enabled)
        end
    end
    view.nativeButtons = {}
    if contains(view.root, view.repair) then
        view.repair:SetEnabled(false)
        display(view.repair, false)
    end
end

local function detach()
    local view = current
    current = nil
    if not view then return end
    if ownsRoot(view) then
        restoreCard(view)
        restoreLabels(view.rowLabels, view.root)
        if contains(view.root, view.repair) then view.repair:RemoveFromHierarchy() end
    end
    view.screen, view.menu, view.actions, view.root, view.repair = nil, nil, nil, nil, nil
    view.rowLabels, view.cardLabels, view.nativeButtons = nil, nil, nil
end

local function canAct(view)
    return current == view and live(view) and view.screen.IsOpen and available()
        and not view.menu.IsDialogOpen and not game.field(view.menu, "SystemMenuOpen")
end

local function refresh(view)
    if not canAct(view) then return end
    view.screen:RefreshTexts()
    if not canAct(view) then return end
    local row = game.field(view.screen, "picked")
    local rows = game.field(view.screen, "rows")
    for i = 0, rows.Count - 1 do
        local button = game.get(rows, i)
        if contains(view.root, button) and button.userData == row then
            view.menu:Focus(button)
            return
        end
    end
end

local function requestRefit(view)
    if not canAct(view) then return end
    local member = game.field(view.screen, "Picked")
    if not member then return end
    local quote, reason = CrewRecovery.quote(member)
    view.menu:PlayRelease()
    if not quote then
        if reason then view.menu:ShowToast(reason, false) end
        refresh(view)
        return
    end

    local message = string.format(text("请本站机库为 %s 整备舰船，恢复原舰与配装？费用 %s。",
        "Have this hangar refit %s's original ship and loadout? Cost: %s."), member.name, GameNames.Credits(quote.price))
    view.menu:ShowDialog(message, function()
        if not canAct(view) or game.field(view.screen, "Picked") ~= member then return end
        -- EndEdit writes the preview ship back to the pilot before the refit changes their loadout.
        if Crew.EditingMember == member then game.call(view.screen, "EndPreview") end
        local ok, notice = CrewRecovery.repair(member, quote)
        if not canAct(view) then return end
        if ok then view.menu:RefreshCredits() end
        if notice then view.menu:ShowToast(notice, false) end
        refresh(view)
    end, false)
end

local function bind(screen)
    if current and current.screen == screen and live(current) then return current end
    detach()
    local actions = game.field(screen, "actions")
    local root = game.field(screen, "root")
    local menu = game.field(screen, "menu")
    if not contains(root, actions) or game.field(menu, "root") ~= root then return end
    local view = { screen = screen, menu = menu, actions = actions, root = root,
        cardLabels = {}, rowLabels = {}, nativeButtons = {} }
    view.repair = Button.__new(function() requestRefit(view) end)
    view.repair:AddToClassList("crew-action")
    view.repair:AddToClassList("crew-action--equip")
    view.repair:AddToClassList("gof-semibold")
    view.repair:SetEnabled(false)
    display(view.repair, false)
    actions:Add(view.repair)
    current = view
    return view
end

local function showContract(view, member)
    local stats = game.field(view.screen, "stats")
    local contract = Localization.Extra("crewContract", "Paid time")
    for i = 0, stats.childCount - 1 do
        local row = stats:ElementAt(i)
        if row.childCount == 2 and row:ElementAt(0).text == contract then
            updateLabel(view.cardLabels, row:ElementAt(1), Crew.Duration(member.paidMs))
            return
        end
    end
end

local function showRecovery(view, member, state)
    local sub = game.field(view.screen, "cardSub")
    updateLabel(view.cardLabels, sub, sub.text .. "  ·  " .. statusText(state))
    showContract(view, member)
    for _, key in ipairs({ "equip", "hold", "swap" }) do
        local button = game.field(view.screen, key)
        view.nativeButtons[button] = button.enabledSelf
        button:SetEnabled(false)
        display(button, false)
    end

    local help, quote, reason
    if state == "missing" then
        help = text("弹射信标仍在发报。下一次停靠时，救援队会接回飞行员。",
            "The escape beacon is transmitting. The rescue crew will pick up the pilot on your next docking.")
    else
        quote, reason = CrewRecovery.quote(member)
        help = reason or text("飞行员已经归队。机库可整备原舰并恢复原配装。",
            "The pilot is back aboard. The hangar can refit their original ship and restore its loadout.")
    end
    updateLabel(view.cardLabels, game.field(view.screen, "cardHelp"), help)
    if quote then
        view.repair.text = string.format(text("整备舰船  ·  %s", "Refit ship  ·  %s"), GameNames.Credits(quote.price))
        view.repair:EnableInClassList("crew-action--expensive", quote.price > Session.Credits)
        view.repair:SetEnabled(true)
        display(view.repair, true)
    end
end

game.patch(screenType, "Build", function(original, screen)
    if available() then
        local view = bind(screen)
        if view then view.rowLabels = {} end   -- Build replaces the native rows.
    elseif current and current.screen == screen then
        detach()
    end
    return original(screen)
end)

game.patch(screenType, "Open", function(original, screen, member)
    if current and current.screen == screen then detach() end
    return original(screen, member)
end)

game.patch(menuType, "OnUIReload", function(original, menu, renderer, root, version)
    if current and current.menu == menu then detach() end
    return original(menu, renderer, root, version)
end)

game.patch(menuType, "OnDisable", function(original, menu)
    if current and current.menu == menu then detach() end
    return original(menu)
end)

game.patch(screenType, "AddRow", function(original, screen, index)
    original(screen, index)
    local view = current
    if not view or view.screen ~= screen or index < 0 or not live(view) then return end
    local state = status(game.get(Session.CrewMembers, index))
    if not state then return end
    local rows = game.field(screen, "rows")
    local row = rows.Count > 0 and game.get(rows, rows.Count - 1)
    if contains(view.root, row) and row.userData == index then
        local label = row:ElementAt(2)
        if contains(view.root, label) then updateLabel(view.rowLabels, label, statusText(state)) end
    end
end)

game.patch(screenType, "Preview", function(original, screen, member, ship)
    if status(member) then return game.call(screen, "EndPreview") end
    return original(screen, member, ship)
end)

game.patch(screenType, "Pick", function(original, screen, index, sound)
    local view = current
    if view and view.screen == screen then
        if live(view) then restoreCard(view) else detach() end
    end
    original(screen, index, sound)
    if current ~= view or not view or view.screen ~= screen or not live(view) then return end
    local member = game.field(screen, "Picked")
    local state = status(member)
    if state then showRecovery(view, member, state) end
end)

for _, method in ipairs({ "Equip", "Hold", "Swap" }) do
    game.patch(screenType, method, function(original, screen)
        if not status(game.field(screen, "Picked")) then return original(screen) end
    end)
end

game.patch(screenType, "NavItems", function(original, screen)
    local items = original(screen)
    local view = current
    if not view or view.screen ~= screen or not live(view) or not screen.IsOpen or not view.repair.enabledSelf then return items end
    local back = game.field(screen, "back")
    for i, item in ipairs(items) do
        if item == back then
            table.insert(items, i, view.repair)
            break
        end
    end
    return items
end)

game.on("scene", detach)
game.on("gameLoaded", detach)
game.on("stop", detach)
