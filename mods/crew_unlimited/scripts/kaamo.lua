local session = game.type("GoF2Remake.Data.Session")
local crew = game.type("GoF2Remake.Data.Crew")
local club = game.type("GoF2Remake.Data.KaamoClub")
local net = game.type("GoF2Remake.Data.NetSession")
local localization = game.type("GoF2Remake.Data.Localization")
local mod_content = game.type("GoF2Remake.Modding.ModContent")
local hangar_type = "GoF2Remake.Data.Hangar"
local window_type = "GoF2Remake.UI.HangarWindow"
local menu_type = "GoF2Remake.UI.StationMenu"
local hangar_api = game.type(hangar_type)
local result = game.type(hangar_type .. ".Result")
local tab = game.type(window_type .. ".Tab")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local button_type = game.type("UnityEngine.UIElements.Button")

local inspected
local action
local reading_swap
local swap_choice
local selling_swap
local using_stored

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

UnlimitedCrewKaamo = {
    available = available,
    openShips = function(screen, member)
        return available(screen, member) and UnlimitedCrewPurchase.openEquip(screen, member, tab.Ships)
    end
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

local function crew_ships(window)
    local member, level, hangar = crew_hangar(window)
    if not member or not crew.Editing or net.Active or level ~= game.station() or club.Ships ~= session.KaamoShips then return end
    local shown = game.field(window, "tab")
    if shown == tab.Ships or (shown == tab.Shop and not window.VipTools) then return member, level, hangar, shown end
end

local function valid_stored(db, ships, index, old)
    if not ships or index < 0 or index >= ships.Count then return end
    local stored = game.get(ships, index)
    if not stored or stored.ship == old or not db:Ship(stored.ship) or not db:Ship(old)
        or mod_content.IsMissingShip(stored.ship) or mod_content.IsMissingShip(old) then return end
    return stored
end

game.patch(hangar_type, "CanUseStored", function(original, hangar, index)
    local verdict = original(hangar, index)
    local read = reading_swap
    if verdict ~= result.AlreadyStored and (verdict ~= result.Ok or not read) then return verdict end
    local menu = game.findOne(menu_type)
    local window = menu and game.field(menu, "hangarWindow")
    local member, level, active_hangar = crew_ships(window)
    if not member or active_hangar ~= hangar then return verdict end
    local old, ships = session.ShipIndex, session.KaamoShips
    local stored = valid_stored(level.Database, ships, index, old)
    if not stored then return verdict end
    if read and read.entered and read.window == window and read.hangar == hangar then
        if read.stored and (read.index ~= index or read.stored ~= stored or read.old ~= old) then read.ambiguous = true end
        read.index, read.stored, read.old, read.incoming = index, stored, old, stored.ship
    end

    -- UseStored replaces the selected row. A second hull of the old
    -- type can occupy that row without touching its existing namesake.
    return result.Ok
end, "int")

local function current_root(plan)
    local root, menu = plan.root, plan.menu
    return root and not root.resourcesReleased and game.field(menu, "root") == root
        and game.field(menu, "hangarWindow") == plan.window
end

local function current_swap(plan)
    if plan.invalid or not current_root(plan) or plan.menu.IsDialogOpen or game.field(plan.menu, "SystemMenuOpen") then return false end
    local member, level, hangar, shown = crew_ships(plan.window)
    return member == plan.member and level == plan.level and hangar == plan.hangar and shown == plan.tab
        and crew.Editing == plan.editing and session.ShipIndex == plan.old and session.KaamoShips == plan.ships
        and valid_stored(level.Database, plan.ships, plan.index, plan.old) == plan.stored
        and plan.stored.ship == plan.incoming and hangar:ShipPrice(plan.old) == plan.price
end

game.patch(hangar_type, "UseStored", function(original, hangar, index)
    if using_stored then
        if using_stored.entered or using_stored.hangar ~= hangar or using_stored.index ~= index then return false end
        using_stored.entered = true
        return original(hangar, index)
    end

    local plan = selling_swap
    if not plan then return original(hangar, index) end
    selling_swap = nil
    local ok, sold, reason = pcall(function()
        if plan.hangar ~= hangar or plan.index ~= index or not current_swap(plan) then return false end
        local sale = UnlimitedCrewKaamoSale
        if not sale then return false end
        return sale.execute(hangar, index, plan.stored, function()
            using_stored = { hangar = hangar, index = index }
            -- The reflection bridge turns CLR exceptions into Lua errors, so the scope always clears.
            local switched_ok, switched = pcall(game.call, hangar, "UseStored", index)
            using_stored = nil
            if not switched_ok then error(switched) end
            return switched
        end, plan.price)
    end)
    if not ok then
        game.log("Crew stored hull sale: " .. tostring(sold))
        return false
    end

    -- A UI error must not fall back to native UseStored after the row has been sold.
    local notified, failure = pcall(function()
        if not current_root(plan) then return end
        if sold then
            game.call(plan.menu, "RefreshCredits")
            game.call(plan.menu, "ShowToast", string.format(text("旧舰已售出，所得 %s。拆下的装备已留在卡莫仓库。",
                "Old hull sold for %s. Demounted equipment is in Kaamo storage."), item_info.Credits(plan.price)), false)
        elseif reason then game.call(plan.menu, "ShowToast", reason, false) end
    end)
    if not notified then game.log("Crew stored hull sale notification: " .. tostring(failure)) end
    return sold == true
end, "int")

local function ask_swap(plan, native_yes)
    local function confirm(sell)
        if swap_choice ~= plan then return end
        swap_choice = nil
        if not current_swap(plan) then
            if current_root(plan) then plan.menu:ShowToast(text("库存或船员状态已变动，请重新选择舰船。",
                "The selected hull or pilot has changed. Choose a stored ship again."), false) end
            return
        end
        if sell then selling_swap = plan end
        -- Call the game's Action directly. Passing it back as a delegate would rewrap it.
        native_yes()
        selling_swap = nil
    end
    local message = string.format(text("为 %s 换上「%s」？\n\n旧舰「%s」可停入卡莫库存，或以 %s 出售。出售时，可拆卸装备和弹药会转入卡莫仓库。",
        "Equip %s with the %s?\n\nThe outgoing %s can be stored at Kaamo or sold for %s. Its removable equipment and ammunition go to Kaamo storage when sold."),
        plan.member.name, item_info.ShipName(plan.incoming), item_info.ShipName(plan.old), item_info.Credits(plan.price))
    swap_choice = plan
    game.call(plan.menu, "ShowChoice", message, text("保留旧舰", "Keep old hull"), text("出售旧舰", "Sell old hull"),
        function() confirm(false) end, function() confirm(true) end, true)
end

game.patch(window_type, "Action", function(original, window, ship_destination_chosen)
    if reading_swap then
        if reading_swap.entered or reading_swap.window ~= window then return end
        reading_swap.entered = true
        return original(window, ship_destination_chosen)
    end
    swap_choice, selling_swap = nil, nil
    if not UnlimitedCrewKaamoSale then return original(window, ship_destination_chosen) end
    local member, level, hangar, shown = crew_ships(window)
    if not member then return original(window, ship_destination_chosen) end
    local menu = game.field(window, "menu")
    local root = menu and game.field(menu, "root")
    local plan = { window = window, member = member, editing = crew.Editing, level = level, hangar = hangar,
        tab = shown, menu = menu, root = root, ships = session.KaamoShips }
    if not current_root(plan) or menu.IsDialogOpen then return original(window, ship_destination_chosen) end

    reading_swap = plan
    local ok, failure = pcall(function()
        game.call(window, "Action", ship_destination_chosen)
        reading_swap = nil
        if plan.invalid or plan.ambiguous or not plan.stored or not current_root(plan) or not menu.IsDialogOpen then return end
        local native_yes = game.field(menu, "dialogAction")
        if type(native_yes) ~= "function" then return end
        plan.price = hangar:ShipPrice(plan.old)
        ask_swap(plan, native_yes)
    end)
    reading_swap = nil
    if not ok then
        if swap_choice == plan then swap_choice = nil end
        game.log("Crew stored hull action: " .. tostring(failure))
    end
end, "bool")

local function clear_swap(window)
    if reading_swap and (not window or reading_swap.window == window) then reading_swap.invalid = true end
    if swap_choice and (not window or swap_choice.window == window) then swap_choice = nil end
    if selling_swap and (not window or selling_swap.window == window) then selling_swap = nil end
end

game.patch(menu_type, "OnUIReload", function(original, menu, renderer, root, version)
    local window = game.field(menu, "hangarWindow")
    if window then clear_swap(window) end
    return original(menu, renderer, root, version)
end)

game.patch(menu_type, "Back", function(original, menu)
    local choice = swap_choice
    if not choice or choice.menu ~= menu then return original(menu) end
    original(menu)
    if swap_choice == choice and (not current_root(choice) or not menu.IsDialogOpen) then swap_choice = nil end
end)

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
    if previous.hid_price and not previous.price.resourcesReleased then
        previous.price:RemoveFromClassList("trade-box--hidden")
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
    local price = game.field(window, "tradePrice")
    local center = price and not price.resourcesReleased and price.parent
    if not data or data.TypeId > 3 or not hangar_api.IsSaleable(item)
        or not trade or trade.resourcesReleased or trade:ClassListContains("trade-box--hidden")
        or not center or center.resourcesReleased or center.parent ~= trade or price.text ~= "" then return end

    local current = { window = window, price = price, hid_price = not price:ClassListContains("trade-box--hidden") }
    local button = button_type.__new(function()
        if action ~= current or current.button.resourcesReleased or current.button.parent ~= center
            or center.resourcesReleased or center.parent ~= trade then return end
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
    button.text = text("装配", "Fit")
    button.tooltip = text("从卡莫仓库直接装到当前船员的飞船上", "Fit from Kaamo storage to this crew pilot's ship")
    -- The hangar polls Enter / A for its separate stock-transfer action.
    button.focusable = false
    button:AddToClassList("trade-arrow")
    button:AddToClassList("trade-arrow-label")
    button:AddToClassList("gof-semibold")
    -- Native trade arrows center a child label. This button draws its own text.
    game.style(button, { unityTextAlign = "MiddleCenter" })
    -- The center column already separates the two transfer controls.
    center:Insert(center:IndexOf(price), button)
    current.button = button
    action = current
    if current.hid_price then price:AddToClassList("trade-box--hidden") end
end)

game.patch(window_type, "Close", function(original, window)
    clear_swap(window)
    if action and action.window == window then remove_action() end
    return original(window)
end)

local function reset_ui()
    clear_swap()
    remove_action()
end

game.on("scene", reset_ui)
game.on("gameLoaded", reset_ui)
game.on("stop", reset_ui)
