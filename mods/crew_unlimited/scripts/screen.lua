local ui = "UnityEngine.UIElements."
local Element = game.type(ui .. "VisualElement")
local Button = game.type(ui .. "Button")
local PickingMode = game.type(ui .. "PickingMode")
local Crew = game.type("GoF2Remake.Data.Crew")
local NetSession = game.type("GoF2Remake.Data.NetSession")
local Session = game.type("GoF2Remake.Data.Session")
local Localization = game.type("GoF2Remake.Data.Localization")
local screenType = "GoF2Remake.UI.CrewScreen"
local deployment = UnlimitedCrewDeployment
local kaamo = UnlimitedCrewKaamo
local purchase = UnlimitedCrewPurchase

local current

local function text(zh, en)
    return Localization.Language:sub(1, 2) == "zh" and zh or en
end

local function display(element, visible)
    game.style(element, { display = visible and "flex" or "none" })
end

local function mounted(root, element)
    return root and not root.resourcesReleased and element and not element.resourcesReleased
        and root:Contains(element)
end

local function detach()
    local view = current
    current = nil
    if not view then return end
    local root = view.root
    for _, mark in pairs(view.marks) do
        if mounted(root, mark.label) then mark.label.text = mark.base end
    end
    for _, node in ipairs({ view.mode, view.assignment, view.inventory }) do
        if mounted(root, node) and node.parent and not node.parent.resourcesReleased then
            node:RemoveFromHierarchy()
        end
    end
    if mounted(root, view.note) then
        view.note.text = view.originalNote
        display(view.note, false)
    end
end

local function updateRows(view, planned, marked)
    local rows = game.field(view.screen, "rows")
    for i = 0, rows.Count - 1 do
        local row = game.get(rows, i)
        local index = row.userData
        if type(index) == "number" and index >= 0 and index < Session.CrewMembers.Count then
            local pilot = game.get(Session.CrewMembers, index)
            local mark = view.marks[index]
            if not mark then
                local labels = row:ElementAt(1)
                local subtitle = labels:ElementAt(1)
                mark = { label = subtitle, base = subtitle.text }
                view.marks[index] = mark
            end
            local status
            if planned[pilot.id] then
                status = text("出战", "Deploying")
            elseif marked[pilot.id] then
                status = text("出战未就绪", "Assigned, unready")
            else
                status = text("待命", "Standby")
            end
            if mark.status ~= status then
                mark.label.text = mark.base .. "  ·  " .. status
                mark.status = status
            end
        end
    end
end

local function refresh(view)
    local manual = deployment.isManual()
    local plan = deployment.plan()
    local planned, marked = {}, {}
    local markedIds = manual and deployment.markedIds() or {}
    for _, id in ipairs(markedIds) do marked[id] = true end
    for _, pilot in ipairs(plan) do planned[pilot.id] = true end
    local total = Session.CrewMembers.Count
    local rosterNote = string.format(text("在册船员 %d 人 · 招募不限人数", "%d crew on roster · Unlimited hiring"), total)
    local wingNote
    if total == 0 then
        wingNote = text("可到空间站酒吧招募船员。", "Hire pilots in the space lounge.")
    elseif manual then
        wingNote = string.format(text("手动编队  %d 人  ·  就绪 %d", "Manual wing  %d assigned  ·  %d ready"),
            #markedIds, #plan)
        view.mode.text = text("切换为自动编队", "Use automatic roster")
    else
        wingNote = string.format(text("自动编队  %d/%d  ·  按已付时长排序", "Automatic wing  %d/%d  ·  By paid time"),
            #plan, deployment.autoMax)
        view.mode.text = text("切换为手动编队", "Use manual roster")
    end
    view.note.text = rosterNote .. "\n" .. wingNote
    view.modeVisible = total > 0
    display(view.note, true)
    display(view.mode, view.modeVisible)
    updateRows(view, planned, marked)

    local pilot = view.member
    view.deployVisible = pilot ~= nil and manual
    view.buyVisible = pilot ~= nil
    view.buyEnabled = view.buyVisible and purchase.available(view.screen, pilot)
    view.inventoryVisible = pilot ~= nil and kaamo.available(view.screen, pilot)
    display(view.assignment, view.deployVisible or view.buyVisible)
    display(view.deploy, view.deployVisible)
    display(view.buy, view.buyVisible)
    display(view.inventory, view.inventoryVisible)
    view.deploy.text = pilot and marked[pilot.id] and text("转为待命", "Stand by") or text("加入出战", "Deploy")
    view.buy.text = text("购买舰船", "Buy ship")
    view.buy.tooltip = view.buyEnabled and text("在船坞为这名船员购舰", "Shop for this pilot's ship")
        or text("本站没有适用的在售舰船", "No eligible ships on sale here")
    view.buy:SetEnabled(view.buyEnabled)
    view.ships.text = text("库存舰船", "Stored ships")
    view.warehouse.text = text("仓库装备", "Warehouse")
end

local function available()
    return Crew.Enabled and not NetSession.Active and not NetSession.SessionGame
end

local function canAct(view)
    return current == view and mounted(view.root, view.note) and game.field(view.menu, "root") == view.root
        and view.screen.IsOpen and available() and not view.menu.IsDialogOpen and not game.field(view.menu, "SystemMenuOpen")
end

local function button(view, parent, action, paired)
    local element = Button.__new(function()
        if not canAct(view) then return end
        view.menu:PlayRelease()
        action()
    end)
    element:AddToClassList("crew-action")
    element:AddToClassList("gof-semibold")
    if paired then game.style(element, { flexGrow = 1, flexBasis = 0, minWidth = 0 }) end
    parent:Add(element)
    return element
end

local function openFor(view, operation)
    if not view.member then return end
    local ok, opened, reason = pcall(operation, view.screen, view.member)
    if ok and opened then return end
    if not ok then game.log("[crew_unlimited] " .. tostring(opened)) end
    view.menu:ShowToast(ok and type(reason) == "string" and reason
        or text("当前无法打开船员机库。", "The pilot's hangar is unavailable."), false)
end

local function actionRow(actions, index)
    local row = Element.__new()
    row.pickingMode = PickingMode.Ignore
    row:AddToClassList("crew-actions-row")
    actions:Insert(index, row)
    return row
end

local function bind(screen)
    if current and current.screen == screen and mounted(current.root, current.note) then return current end
    detach()
    local root = game.field(screen, "root")
    local note = game.field(screen, "note")
    local actions = game.field(screen, "actions")
    if not mounted(root, note) or not mounted(root, actions) then return end
    local view = {
        screen = screen, menu = game.field(screen, "menu"), root = root, note = note,
        originalNote = note.text, marks = {},
    }
    view.mode = button(view, note.parent, function()
        deployment.setManual(not deployment.isManual())
        refresh(view)
    end)
    note.parent:Insert(note.parent:IndexOf(note) + 1, view.mode)

    view.assignment = actionRow(actions, 1)
    view.deploy = button(view, view.assignment, function()
        if not view.member or not deployment.isManual() then return end
        if not deployment.toggle(view.member) then
            view.menu:ShowToast(text("当前无法调整这名船员的出战状态。", "This pilot's assignment is unavailable."), false)
        end
        refresh(view)
    end, true)
    game.style(view.deploy, { marginRight = 6 })
    view.buy = button(view, view.assignment, function() openFor(view, purchase.open) end, true)

    view.inventory = actionRow(actions, 2)
    view.ships = button(view, view.inventory, function() openFor(view, kaamo.openShips) end, true)
    game.style(view.ships, { marginRight = 6 })
    view.warehouse = button(view, view.inventory, function() openFor(view, kaamo.openStore) end, true)
    current = view
    return view
end

game.patch(screenType, "Build", function(original, screen)
    if current and current.screen == screen then
        current.member = nil
        current.marks = {}
    end
    original(screen)
    if not available() then
        if current and current.screen == screen then detach() end
        return
    end
    local view = bind(screen)
    if view and not view.member then refresh(view) end
end)

-- The spare places counted by the native screen are a hiring gate.
-- Keep the roster list for actual pilots.
game.patch(screenType, "AddEmptyRow", function(original, screen)
    if not available() then return original(screen) end
end)

game.patch(screenType, "FillCard", function(original, screen, member, row, ship)
    original(screen, member, row, ship)
    if not available() then
        if current and current.screen == screen then detach() end
        return
    end
    local view = bind(screen)
    if not view then return end
    view.member = member
    refresh(view)
end)

game.patch(screenType, "NavItems", function(original, screen)
    local items = original(screen)
    local view = current
    if not view or view.screen ~= screen or not screen.IsOpen or not mounted(view.root, view.mode) then return items end
    local nav = {}
    local rowCount = game.field(screen, "rows").Count
    local back = game.field(screen, "back")
    for i, item in ipairs(items) do
        if i == rowCount + 1 and view.modeVisible then nav[#nav + 1] = view.mode end
        if item == back then
            if view.deployVisible then nav[#nav + 1] = view.deploy end
            if view.buyEnabled then nav[#nav + 1] = view.buy end
            if view.inventoryVisible then
                nav[#nav + 1] = view.ships
                nav[#nav + 1] = view.warehouse
            end
        end
        nav[#nav + 1] = item
    end
    return nav
end)

game.on("scene", detach)
game.on("gameLoaded", detach)
game.on("stop", detach)
