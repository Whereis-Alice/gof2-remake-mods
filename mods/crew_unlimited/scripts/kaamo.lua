local session = game.type("GoF2Remake.Data.Session")
local crew = game.type("GoF2Remake.Data.Crew")
local club = game.type("GoF2Remake.Data.KaamoClub")
local net = game.type("GoF2Remake.Data.NetSession")
local localization = game.type("GoF2Remake.Data.Localization")
local mod_content = game.type("GoF2Remake.Modding.ModContent")
local hangar_type = "GoF2Remake.Data.Hangar"
local window_type = "GoF2Remake.UI.HangarWindow"
local hangar_api = game.type(hangar_type)
local result = game.type(hangar_type .. ".Result")
local tab = game.type(window_type .. ".Tab")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local button_type = game.type("UnityEngine.UIElements.Button")

local inspected
local action

local function text(zh, en)
    return localization.Language:sub(1, 2) == "zh" and zh or en
end

local function at_kaamo(level)
    local station = level and level.Station
    if not station or station.index ~= club.Station or not club.Owned
        or net.SessionGame or game.multiplayer() ~= "none" then return false end
    local scene = game.scene()
    if scene == "Station" then return true end
    local space = scene == "Space" and game.space()
    return not not (space and space.DockedInOrbit and level.DockedInOrbit)
end

local function available(screen, member)
    if not screen or not screen.IsOpen or not member or member.id <= 0 or member.ship < 0
        or not crew.Enabled or crew.EditingMember ~= member or crew.CargoPartner
        or not session.CrewMembers:Contains(member) or game.field(screen, "Picked") ~= member then return false end
    return at_kaamo(game.field(screen, "level"))
end

local function open_tab(screen, member, target)
    return available(screen, member) and UnlimitedCrewPurchase.openEquip(screen, member, target)
end

UnlimitedCrewKaamo = {
    available = available,
    openShips = function(screen, member) return open_tab(screen, member, tab.Ships) end,
    openStore = function(screen, member) return open_tab(screen, member, tab.Shop) end
}

local function crew_hangar(window)
    local member = window and window.IsOpen and window.EquippingMember
    if not member or member.id <= 0 or member ~= crew.EditingMember or crew.CargoPartner or not crew.Enabled
        or not session.CrewMembers:Contains(member) then return end
    local level = game.field(window, "level")
    if not at_kaamo(level) then return end
    local hangar = game.field(window, "hangar")
    local stock = hangar and hangar.Stock
    if not stock or hangar.Station ~= club.Station or hangar.TransferTo or stock.items ~= session.KaamoItems then return end
    return member, level, hangar
end

game.patch(hangar_type, "CanUseStored", function(original, hangar, index)
    local verdict = original(hangar, index)
    if verdict ~= result.AlreadyStored or not crew.Editing or net.Active then return verdict end
    local menu = game.findOne("GoF2Remake.UI.StationMenu")
    local window = menu and game.field(menu, "hangarWindow")
    local member, level, active_hangar = crew_hangar(window)
    if not member or active_hangar ~= hangar or level ~= game.station() or club.Ships ~= session.KaamoShips then return verdict end
    local shown = game.field(window, "tab")
    if shown ~= tab.Ships and (shown ~= tab.Shop or window.VipTools) then return verdict end

    local stored = game.get(session.KaamoShips, index)
    local db = level.Database
    local old = session.ShipIndex
    if not stored or stored.ship == old or not db:Ship(stored.ship) or not db:Ship(old)
        or mod_content.IsMissingShip(stored.ship) or mod_content.IsMissingShip(old) then return verdict end

    -- UseStored replaces the selected row. A second hull of the old
    -- type can occupy that row without touching its existing namesake.
    return result.Ok
end, "int")

local function warehouse_row(warehouse, item)
    for index = 0, warehouse.Count - 1 do
        local stack = game.get(warehouse, index)
        if stack and stack.item == item and stack.amount > 0 then return index, stack end
    end
end

local function clone_stacks(stacks)
    local copy = stacks:GetRange(0, 0)
    for index = 0, stacks.Count - 1 do
        local stack = game.get(stacks, index)
        if stack then copy:Add(stack:Clone()) end
    end
    return copy
end

local function mount(hangar, item)
    local warehouse = session.KaamoItems
    local index, stack = warehouse_row(warehouse, item)
    if not stack or not hangar_api.IsSaleable(item) then
        return false, text("仓库里没有这件可用装备。", "This item is unavailable in storage.")
    end

    local cargo, equipment, secondary = session.Cargo, session.Equipment, session.SelectedSecondary
    local quantity = stack.amount
    local staged_stack
    local ok, mounted, reason = pcall(function()
        local staged_cargo = warehouse:GetRange(0, 0)
        staged_stack = stack:Clone()
        staged_cargo:Add(staged_stack)
        session.Equipment = clone_stacks(equipment)
        -- Native mounting reads from Session.Cargo. Lend it only the stock
        -- stack being fitted, so the player's hold is never a source or sink.
        session.Cargo = staged_cargo
        local allowed = game.call(hangar, "CanMount", item)
        if allowed == result.Swap then
            return false, text("先卸下同类装备，再从仓库装配。", "Remove the existing equipment before fitting this item.")
        end
        if allowed ~= result.Ok or not game.call(hangar, "Mount", item) then
            return false, text("这艘船没有适配此装备的可用槽位。", "This ship has no suitable free slot for the item.")
        end
        if staged_stack.amount < 0 or staged_stack.amount >= quantity
            or (staged_cargo.Count > 0 and not (staged_cargo.Count == 1 and game.get(staged_cargo, 0) == staged_stack)) then
            return false
        end
        for i = 0, session.Equipment.Count - 1 do
            if game.get(session.Equipment, i).amount < 0 then return false end
        end
        if session.KaamoItems ~= warehouse or index >= warehouse.Count or game.get(warehouse, index) ~= stack
            or stack.amount ~= quantity then return false end
        if staged_stack.amount == 0 then
            game.call(warehouse, "RemoveAt", index)
        else
            stack.amount = staged_stack.amount
        end
        return true
    end)
    session.Cargo = cargo
    session.SelectedSecondary = secondary
    if ok and mounted then return true end
    session.Equipment = equipment
    if not ok then game.log("Kaamo crew mounting: " .. tostring(mounted)) end
    return false, reason or text("装配未完成，仓库装备已保留。", "The item could not be fitted and remains in storage.")
end

local function remove_action()
    local previous = action
    action = nil
    if not previous then return end
    local button = previous.button
    if not button.resourcesReleased and button.parent and not button.parent.resourcesReleased then
        button:RemoveFromHierarchy()
    end
end

game.patch(hangar_type, "StockOf", function(original, hangar, item)
    local count = original(hangar, item)
    if inspected and inspected.hangar == hangar and count > 0 then
        -- The private Row type cannot cross the Lua bridge. For a visible
        -- trade box the native details renderer queries exactly its item.
        if inspected.item ~= nil and inspected.item ~= item then inspected.ambiguous = true end
        inspected.item = item
    end
    return count
end, "int")

game.patch(window_type, "ShowDetails", function(original, window)
    remove_action()
    if game.field(window, "tab") ~= tab.Shop then return original(window) end
    local member, level, hangar = crew_hangar(window)
    if not hangar then return original(window) end
    local db = level.Database

    local previous = inspected
    local read = { hangar = hangar }
    inspected = read
    local drawn, failure = pcall(original, window)
    inspected = previous
    if not drawn then error(failure) end

    local item = not read.ambiguous and read.item
    local data = item and db:Item(item)
    local trade = game.field(window, "tradeBox")
    local parent = trade and trade.parent
    if not data or data.TypeId > 3 or not hangar_api.IsSaleable(item)
        or not parent or trade:ClassListContains("trade-box--hidden") then return end

    local current = { window = window }
    local button = button_type.__new(function()
        if action ~= current or current.button.resourcesReleased then return end
        if game.field(window, "tab") ~= tab.Shop then return end
        local pilot, _, live_hangar = crew_hangar(window)
        local menu = game.field(window, "menu")
        if pilot ~= member or live_hangar ~= hangar or not menu or menu.IsDialogOpen then return end
        menu:PlayRelease()
        local fitted, message = mount(hangar, item)
        if fitted then
            menu:PlayClip(menu.shopMount)
            local name = item_info.ItemName(item)
            message = text("已从卡莫仓库装配「" .. name .. "」。", "Fitted " .. name .. " from Kaamo storage.")
            game.call(window, "Rebuild")
        end
        menu:ShowToast(message, false)
    end)
    button.name = "unlimited-crew-mount-from-kaamo"
    button.text = text("从仓库装配", "Fit from storage")
    -- The hangar polls Enter / A for its separate stock-transfer action.
    button.focusable = false
    button:AddToClassList("station-button")
    button:AddToClassList("gof-semibold")
    game.style(button, { marginTop = 6, minHeight = 40 })
    parent:Insert(parent:IndexOf(trade) + 1, button)
    current.button = button
    action = current
end)

game.patch(window_type, "Close", function(original, window)
    if action and action.window == window then remove_action() end
    return original(window)
end)

game.on("scene", remove_action)
game.on("stop", remove_action)
