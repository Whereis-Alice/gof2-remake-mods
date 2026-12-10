local session = game.type("GoF2Remake.Data.Session")
local crew = game.type("GoF2Remake.Data.Crew")
local club = game.type("GoF2Remake.Data.KaamoClub")
local net = game.type("GoF2Remake.Data.NetSession")
local settings = game.type("GoF2Remake.Data.Settings")
local localization = game.type("GoF2Remake.Data.Localization")
local mod_content = game.type("GoF2Remake.Modding.ModContent")
local hangar_type = "GoF2Remake.Data.Hangar"
local hangar_api = game.type(hangar_type)

local sale

local function text(zh, en)
    return localization.Language:sub(1, 2) == "zh" and zh or en
end

local function dock_for(hangar)
    if not hangar or not club.Owned or not crew.Enabled or not crew.Editing or crew.CargoPartner
        or net.Active or net.SessionGame or game.multiplayer() ~= "none"
        or hangar.Station ~= club.Station or hangar.TransferTo then return end
    local member = crew.EditingMember
    if not member or member.id <= 0 or not session.CrewMembers:Contains(member) then return end
    local level = game.station()
    local station = level and level.Station
    local stock = hangar.Stock
    if not station or station.index ~= club.Station or not level.Database
        or not stock or stock ~= level.Stock or not stock.items or stock.items ~= session.KaamoItems then return end
    local scene = game.scene()
    if scene == "Space" then
        local orbit = game.space()
        if not level.DockedInOrbit or not orbit or not orbit.DockedInOrbit then return end
    elseif scene ~= "Station" then return end
    return level
end

local function snapshot(stacks)
    if not stacks then return end
    local original = stacks:GetRange(0, stacks.Count)
    local fields = {}
    for i = 0, original.Count - 1 do
        local stack = game.get(original, i)
        if stack then
            fields[i] = { item = stack.item, amount = stack.amount, slot = stack.slot, builtIn = stack.builtIn }
        end
    end
    return { list = stacks, original = original, fields = fields }
end

local function restore_stacks(saved)
    if not saved then return end
    local list, original = saved.list, saved.original
    list:Clear()
    for i = 0, original.Count - 1 do
        local stack, fields = game.get(original, i), saved.fields[i]
        if stack then
            stack.item, stack.amount, stack.slot, stack.builtIn = fields.item, fields.amount, fields.slot, fields.builtIn
        end
        list:Add(stack)
    end
end

local function roll_back(previous)
    session.ShipIndex, session.ShipMods = previous.ship, previous.mods
    session.SelectedSecondary = previous.secondary
    session.Equipment, session.Cargo, session.KaamoItems = previous.gear.list, previous.cargo.list, previous.warehouse.list
    for _, saved in ipairs({ previous.gear, previous.cargo, previous.warehouse }) do restore_stacks(saved) end
    restore_stacks(previous.incoming_gear)
    session.KaamoShips = previous.ships
    previous.ships:Clear()
    for i = 0, previous.rows.Count - 1 do previous.ships:Add(game.get(previous.rows, i)) end
end

local function equal_amounts(a, b)
    for item, amount in pairs(a) do if (b[item] or 0) ~= amount then return false end end
    for item, amount in pairs(b) do if (a[item] or 0) ~= amount then return false end end
    return true
end

local function warehouse_amounts(warehouse)
    local amounts = {}
    for i = 0, warehouse.Count - 1 do
        local row = game.get(warehouse, i)
        if row then amounts[row.item] = (amounts[row.item] or 0) + row.amount end
    end
    return amounts
end

local function saleable_units(db, equipment)
    local units = {}
    for i = 0, (equipment and equipment.Count or 0) - 1 do
        local stack = game.get(equipment, i)
        if stack and not stack.builtIn and hangar_api.IsSaleable(stack.item) then
            units[stack.item] = (units[stack.item] or 0) + hangar_api.UnitsOf(db, stack)
        end
    end
    return units
end

local function mods_match(value, original)
    local count = original and original.Count or 0
    if not value or value.Count ~= count then return false end
    for i = 0, count - 1 do if game.get(value, i) ~= game.get(original, i) then return false end end
    return true
end

local function rows_match(ships, original, index, returned)
    local removed = returned == nil
    if ships.Count ~= original.Count - (removed and 1 or 0) then return false end
    for i = 0, ships.Count - 1 do
        local row
        if not removed and i == index then
            row = returned
        else
            row = game.get(original, removed and i >= index and i + 1 or i)
        end
        if game.get(ships, i) ~= row then return false end
    end
    return true
end

game.patch(settings, "get_KaamoKeepsEquipment", function(original)
    if sale and sale.phase == "exchange" then return true end
    return original()
end)

game.patch(hangar_type, "ChangeCredits", function(original, delta)
    if not sale then return original(delta) end
    if sale.phase == "selling" and sale.credit == nil and delta == sale.price then
        sale.credit = delta
    else
        sale.invalid_credit = true
    end
end, "long")

local function native_step(deal, phase, call, ...)
    deal.phase = phase
    sale = deal
    local ok, value = pcall(call, ...)
    sale = nil
    if not ok then error(value, 0) end
    return value
end

local function execute(hangar, index, stored, use_native, quoted_price)
    local function stale()
        return false, text("船员或库存已变动，请重新选择。", "The crew or inventory changed. Select the ship again.")
    end
    if sale or not stored or type(index) ~= "number" or index % 1 ~= 0
        or type(use_native) ~= "function" or not session.Equipment or not session.Cargo then return stale() end
    local level = dock_for(hangar)
    local ships = session.KaamoShips
    if not level or not ships or club.Ships ~= ships or index < 0 or index >= ships.Count
        or game.get(ships, index) ~= stored then return stale() end
    local db = level.Database
    local outgoing, incoming = session.ShipIndex, stored.ship
    if incoming == outgoing or not db:Ship(incoming) or not db:Ship(outgoing)
        or mod_content.IsMissingShip(incoming) or mod_content.IsMissingShip(outgoing) then return stale() end

    local before = {
        ship = outgoing, mods = session.ShipMods, secondary = session.SelectedSecondary,
        gear = snapshot(session.Equipment), cargo = snapshot(session.Cargo), warehouse = snapshot(session.KaamoItems),
        incoming_gear = snapshot(stored.equipment), ships = ships, rows = ships:GetRange(0, ships.Count)
    }
    local member, editing = crew.EditingMember, crew.Editing
    local expected_goods = warehouse_amounts(before.warehouse.list)
    local old_equipment = saleable_units(db, before.gear.list)
    for item, units in pairs(old_equipment) do expected_goods[item] = (expected_goods[item] or 0) + units end
    local function exchanged()
        return session.ShipIndex == incoming and mods_match(session.ShipMods, stored.mods)
            and crew.EditingMember == member and crew.Editing == editing and dock_for(hangar) == level
            and session.KaamoShips == ships and club.Ships == ships and session.KaamoItems == before.warehouse.list
    end

    local deal = { price = quoted_price }
    local ok, exchanged_and_sold = pcall(function()
        local used = native_step(deal, "exchange", function()
            return game.call(settings, "get_KaamoKeepsEquipment") and use_native()
        end)
        if not used then return false end
        if deal.invalid_credit or not exchanged() then return false end
        local returned = game.get(ships, index)
        if not returned or returned.ship ~= outgoing or before.rows:Contains(returned)
            or not rows_match(ships, before.rows, index, returned) or not mods_match(returned.mods, before.mods)
            or not equal_amounts(saleable_units(db, returned.equipment), old_equipment) then return false end

        if game.call(hangar, "StoredPrice", index) ~= deal.price then return false end
        local sold = native_step(deal, "selling", game.call, hangar, "SellStored", index)
        if not sold or deal.invalid_credit or deal.credit == nil or not exchanged()
            or not rows_match(ships, before.rows, index)
            or not equal_amounts(warehouse_amounts(before.warehouse.list), expected_goods) then return false end

        -- Commit the native payment only after the two inventory changes pass.
        -- The player's 64-bit balance never travels through a Lua number.
        game.call(hangar_api, "ChangeCredits", deal.credit)
        return true
    end)
    if ok and exchanged_and_sold then return true end

    if not ok then game.log("Kaamo crew ship sale: " .. tostring(exchanged_and_sold)) end
    local restored, failure = pcall(roll_back, before)
    if not restored then
        game.log("Kaamo crew ship sale rollback: " .. tostring(failure))
        return false, text("出售中断，未能恢复交易前状态。", "The sale was interrupted and its previous state could not be restored.")
    end
    return false, text("出售未完成，舰船和装备已恢复。", "The sale did not finish. Ships and equipment were restored.")
end

UnlimitedCrewKaamoSale = { execute = execute }
