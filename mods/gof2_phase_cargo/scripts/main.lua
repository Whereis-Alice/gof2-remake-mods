local session = game.type("GoF2Remake.Data.Session")
local database = game.type("GoF2Remake.Data.Database")
local localization = game.type("GoF2Remake.Data.Localization")
local shop = game.type("GoF2Remake.Data.Shop")
local hangar = game.type("GoF2Remake.Data.Hangar")
local club = game.type("GoF2Remake.Data.KaamoClub")
local crew = game.type("GoF2Remake.Data.Crew")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local item_stack = game.type("GoF2Remake.Data.ItemStack")

local fuel_id = 122
local max_stack = 2147483647
local dealer_station = 10 -- Thynome
local equipment = { send = "blind_spot", receive = "echo" }
local equipment_keys = { equipment.send, equipment.receive }

local function equipment_id(key)
    return game.item("gof2_phase_cargo:" .. key)
end

local function directional_item_id(direction)
    local key = equipment[direction]
    if key then return equipment_id(key) end
end

local function text(zh, en)
    if localization.Language:sub(1, 2) == "zh" then return zh end
    return en
end

local function docked()
    local scene = game.scene()
    if scene ~= "Station" and scene ~= "Space" then return false end
    local station = game.station()
    if not station or not station.Station then return false end
    if scene == "Station" then return true end
    local space = game.space()
    return station.DockedInOrbit and space ~= nil and space.DockedInOrbit
end

local function mounted(direction)
    local id = directional_item_id(direction)
    local equipped = session.Equipment
    if not id or not equipped then return false end
    for index = 0, equipped.Count - 1 do
        local stack = game.get(equipped, index)
        if stack and stack.item == id and stack.amount > 0 then return true end
    end
    return false
end

local function eligible(direction)
    if not equipment[direction] or game.multiplayer() ~= "none" then
        return false, text("相位货运设备仅可在单人战役使用。", "Phase cargo equipment is available in single player.")
    end
    if crew.Editing ~= nil or crew.CargoPartner ~= nil then
        return false, text("请切回当前驾驶飞船的货舱。", "Switch back to your own ship's hold.")
    end
    if not club.Owned then
        return false, text("远端仓库尚未解锁。", "The remote warehouse is not available yet.")
    end
    if not mounted(direction) then
        if direction == "send" then
            return false, text("请先安装「盲点」相位投送器。", "Fit a Blind Spot Phase Transmitter first.")
        end
        return false, text("请先安装「回声」相位接收器。", "Fit an Echo Phase Receiver first.")
    end
    if docked() then return true end
    if direction == "send" and game.scene() == "Space" then
        local level = game.space()
        if level and level.LaunchCameraOver and not level.Cutscene and not level.DockedInOrbit
            and level.Navigation and not level.Navigation.Jumping then
            return true
        end
    end
    if direction == "receive" then
        return false, text("停靠空间站后才能取回货物。", "Dock at a station to retrieve cargo.")
    end
    return false, text("当前阶段无法投送货物。", "Cargo cannot be sent at this point in the flight.")
end

local function count_items(list)
    local counts = {}
    for index = 0, list.Count - 1 do
        local row = game.get(list, index)
        if row and row.amount > 0 then
            counts[row.item] = (counts[row.item] or 0) + row.amount
        end
    end
    return counts
end

local function can_move(direction, id, item)
    return item ~= nil and (direction == "receive" or (id ~= fuel_id and hangar.IsSaleable(id)))
end

local function location()
    if docked() then return game.station() end
    return game.space()
end

local function snapshot(direction)
    local ok, reason = eligible(direction)
    if not ok then return nil, reason end
    local db = database.Shared
    local hold, warehouse = session.Cargo, session.KaamoItems
    if not db or not hold or not warehouse or hold == warehouse then
        return nil, text("无法读取货舱或仓库。", "The hold or warehouse could not be read.")
    end
    local counts = count_items(direction == "send" and hold or warehouse)
    local rows = {}
    for id, amount in pairs(counts) do
        local item = db:Item(id)
        if can_move(direction, id, item) then
            rows[#rows + 1] = {
                id = id, name = item_info.ItemName(id), category = item_info.Category(item),
                amount = amount, type = item.TypeId, commodity = item.TypeId > 3 and id ~= fuel_id
            }
        end
    end
    table.sort(rows, function(a, b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    return {
        rows = rows, energy = shop.CargoOf(fuel_id), free = shop.FreeCargo(db),
        direction = direction, scene = game.scene(), location = location(), ship = session.ShipIndex,
        ship_mods = session.ShipMods, hold = hold, warehouse = warehouse, db = db
    }
end

-- Build both replacement lists before touching the live inventory. Keep their
-- list identities because the home station can use the warehouse as its stock.
local function prepare(list, deltas, counts, sorted)
    local result = list:GetRange(0, 0)
    local pending = {}
    for id, change in pairs(deltas) do
        pending[id] = (counts[id] or 0) + change
    end
    for i = 0, list.Count - 1 do
        local row = game.get(list, i)
        local id = row and row.item
        if id == nil or deltas[id] == nil then
            result:Add(row)
        elseif pending[id] ~= nil then
            if pending[id] > 0 then result:Add(item_stack.__new(id, pending[id])) end
            pending[id] = nil
        end
    end
    local new_ids = {}
    for id, amount in pairs(pending) do
        if amount > 0 then new_ids[#new_ids + 1] = id end
    end
    table.sort(new_ids)
    for _, id in ipairs(new_ids) do
        local at = result.Count
        if sorted then
            for i = 0, result.Count - 1 do
                local row = game.get(result, i)
                if row and row.item > id then
                    at = i
                    break
                end
            end
        end
        result:Insert(at, item_stack.__new(id, pending[id]))
    end
    return result
end

local function replace_contents(target, rows)
    -- game.call translates managed exceptions into Lua errors for pcall.
    game.call(target, "Clear")
    game.call(target, "AddRange", rows)
end

local function commit(direction, requests, shown)
    local ok, reason = eligible(direction)
    if not ok then return false, reason end
    local hold, warehouse, db = session.Cargo, session.KaamoItems, database.Shared
    if not shown or shown.direction ~= direction or shown.scene ~= game.scene() or shown.location ~= location()
        or shown.ship ~= session.ShipIndex or shown.ship_mods ~= session.ShipMods
        or shown.hold ~= hold or shown.warehouse ~= warehouse or shown.db ~= db then
        return false, text("货舱或停靠状态已变，请重新选择。", "The hold or docking state changed. Review the selection again.")
    end
    if type(requests) ~= "table" or next(requests) == nil then
        return false, text("请选择要转运的物品。", "Select cargo to transfer.")
    end

    local hold_counts, warehouse_counts = count_items(hold), count_items(warehouse)
    if (hold_counts[fuel_id] or 0) < 1 then
        return false, text("本舰货舱至少需要 1 个能量元。", "Your ship needs at least 1 Energy Cell in its hold.")
    end
    local sending = direction == "send"
    local source = sending and hold_counts or warehouse_counts
    local hold_delta, warehouse_delta = { [fuel_id] = -1 }, {}
    local offered = {}
    for _, row in ipairs(shown.rows) do offered[row.id] = row.amount end
    local kinds, amount = 0, 0
    for id, units in pairs(requests) do
        if type(id) ~= "number" or not offered[id] or type(units) ~= "number"
            or units < 1 or units > max_stack or units ~= math.floor(units)
            or units > offered[id] or not can_move(direction, id, db:Item(id)) then
            return false, text("选中的物品或数量无效，请重新选择。", "An item or quantity is invalid. Review the selection again.")
        end
        if (source[id] or 0) < units then
            return false, text("可转运数量已变，请重新选择。", "Available quantities changed. Review the selection again.")
        end
        amount, kinds = amount + units, kinds + 1
        hold_delta[id] = (hold_delta[id] or 0) + (sending and -units or units)
        warehouse_delta[id] = sending and units or -units
    end
    local free = shop.FreeCargo(db)
    if not sending and amount > free + 1 then
        local shortage = amount - free - 1
        return false, text("货舱空间不足，还差 " .. shortage .. " 吨。", "Not enough cargo space. Short by " .. shortage .. " t.")
    end
    for id, delta in pairs(hold_delta) do
        if (hold_counts[id] or 0) + delta > max_stack then
            return false, text("货舱中的同类物品已达堆叠上限。", "An item would exceed the hold's stack limit.")
        end
    end
    for id, delta in pairs(warehouse_delta) do
        if (warehouse_counts[id] or 0) + delta > max_stack then
            return false, text("仓库中的同类物品已达堆叠上限。", "An item would exceed the warehouse's stack limit.")
        end
    end

    local before_hold, before_warehouse, after_hold, after_warehouse
    local staged, stage_error = pcall(function()
        before_hold = hold:GetRange(0, hold.Count)
        before_warehouse = warehouse:GetRange(0, warehouse.Count)
        after_hold = prepare(hold, hold_delta, hold_counts, false)
        after_warehouse = prepare(warehouse, warehouse_delta, warehouse_counts, true)
    end)
    if not staged then
        game.log("Phase cargo could not prepare the transfer: " .. tostring(stage_error))
        return false, text("无法准备这次转运，货物和能量元均已保留。", "Could not prepare the transfer. Cargo and Energy Cells were kept.")
    end
    local committed, commit_error = pcall(function()
        replace_contents(hold, after_hold)
        replace_contents(warehouse, after_warehouse)
    end)
    if not committed then
        local restored_hold = pcall(replace_contents, hold, before_hold)
        local restored_warehouse = pcall(replace_contents, warehouse, before_warehouse)
        game.log("Phase cargo transfer failed: " .. tostring(commit_error))
        if not restored_hold or not restored_warehouse then
            game.log("Phase cargo could not restore both inventory lists.")
            return false, text("转运意外中断，请检查本舰货舱和远端库存。", "The transfer was interrupted. Check the hold and remote inventory.")
        end
        return false, text("转运失败，货物和能量元均已还原。", "The transfer failed. Cargo and Energy Cells were restored.")
    end

    local message
    if sending then
        message = text("已寄存 " .. amount .. " 吨 · 消耗 1 个能量元", "Sent " .. amount .. " t · 1 Energy Cell used")
    else
        message = text("已取回 " .. amount .. " 吨 · 消耗 1 个能量元", "Retrieved " .. amount .. " t · 1 Energy Cell used")
    end
    return true, message, {
        amount = amount, kinds = kinds, direction = direction, message = message,
        free = free + 1 + (sending and amount or -amount), energy = hold_counts[fuel_id] + hold_delta[fuel_id]
    }
end

PhaseCargo = {
    text = text, item_id = directional_item_id, docked = docked, mounted = mounted,
    eligible = eligible, snapshot = snapshot, commit = commit
}

game.patch("GoF2Remake.UI.ItemInfo", "Category", function(original, item)
    if item and (item.index == equipment_id(equipment.send) or item.index == equipment_id(equipment.receive)) then
        return text("相位货运设备", "Phase cargo equipment")
    end
    return original(item)
end, "ItemData")

-- These seatless cabin bases occupy regular slots. Drop the inherited seat
-- statistic from their item cards, while keeping the configured zero capacity.
game.on("database", function(db)
    for _, key in ipairs(equipment_keys) do
        local id = equipment_id(key)
        local item = id and db:Item(id)
        if item and item:HasAttr(34) then
            local keys, values = {}, {}
            local original_keys, original_values = item.attrKeys, item.attrValues
            for index, attribute in ipairs(original_keys) do
                if attribute ~= 34 then
                    keys[#keys + 1] = attribute
                    values[#values + 1] = original_values[index]
                end
            end
            item.attrKeys = keys
            item.attrValues = values
        end
    end
end)

-- Recently visited stations may have stock from before the mod was installed.
local unlocks = game.type("GoF2Remake.Modding.ModUnlocks")
local campaigns = game.type("GoF2Remake.Modding.ModCampaigns")
game.patch("GoF2Remake.Data.Shop", "EnterStation", function(original, db, station)
    local stock = original(db, station)
    if station == dealer_station and stock and stock.items and game.multiplayer() == "none" then
        local counts = count_items(stock.items)
        for _, key in ipairs(equipment_keys) do
            local id = equipment_id(key)
            if id and db:Item(id) and not counts[id] and unlocks.ItemAvailable(id) and campaigns.ItemAllowed(db, id) then
                shop.InsertStock(stock, item_stack.__new(id, 2))
            end
        end
    end
    return stock
end, "Database, int")
