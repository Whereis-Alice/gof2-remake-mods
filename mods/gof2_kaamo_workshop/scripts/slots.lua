local workshop = KaamoWorkshop
local session = game.type("GoF2Remake.Data.Session")
local crew = game.type("GoF2Remake.Data.Crew")
local kit_rules = game.type("GoF2Remake.Modding.KitRules")
local ship_slots = game.type("GoF2Remake.Data.ShipSlots")
local weapon_mount = game.type("GoF2Remake.Data.WeaponMount")
local turret_id = 38002
local slot_fields = { [0] = "primary", [1] = "secondary", [2] = "turret" }
local slot_upgrades = { [0] = 38001, [1] = 38003, [2] = turret_id }

local function is_player_ship(index)
    return index == session.ShipIndex and workshop.deployed()
        and crew.Editing == nil and crew.CargoPartner == nil
end

-- Hangar.SlotCount, fitting at docking, and switching to a stored hull all
-- read these effective counts. The stock ship and other hulls keep their data.
game.patch("GoF2Remake.Modding.KitRules", "Slots", function(original, ship)
    local base = original(ship)
    if not base or not ship or workshop.stats_base_ship == ship or not is_player_ship(ship.index) then return base end

    local primary = workshop.level(slot_upgrades[0])
    local turret = workshop.level(turret_id)
    local secondary = workshop.level(slot_upgrades[1])
    if primary == 0 and turret == 0 and secondary == 0 then return base end

    local upgraded = ship_slots.__new()
    upgraded.primary = base.primary + primary
    upgraded.secondary = base.secondary + secondary
    upgraded.turret = base.turret + turret
    upgraded.equipment = base.equipment
    return upgraded
end, "ShipData")

-- Custom ships can restrict their original hardpoints. Purchased slots
-- take any weapon of the corresponding type while keeping those filters.
game.patch("GoF2Remake.Data.Hangar", "SlotAccepts", function(original, db, ship, equipment, kind, place, item_id)
    local upgrade = slot_upgrades[kind]
    if db and upgrade and place >= 0 and equipment == session.Equipment and is_player_ship(ship) then
        local extra = workshop.level(upgrade)
        if extra > 0 then
            local slots = kit_rules.Slots(db:Ship(ship))
            local total = slots and slots[slot_fields[kind]] or 0
            if place >= total - extra and place < total then
                local item = db:Item(item_id)
                if item and item.TypeId == kind then return true end
            end
        end
    end
    return original(db, ship, equipment, kind, place, item_id)
end, "Database, int, IList<ItemStack>, int, int, int")

-- The native guns and launchers reuse model mounts if there are extra
-- installed weapons. Turrets instead require one mount per slot.
local mounting_player_turrets = false

local function use_player_mounts(original, db, ship, equipment, ...)
    if not is_player_ship(ship) or workshop.level(turret_id) == 0 then
        return original(...)
    end

    local previous = mounting_player_turrets
    mounting_player_turrets = { db = db, ship = ship, equipment = equipment }
    local ok, result = pcall(original, ...)
    mounting_player_turrets = previous
    if not ok then error(result, 0) end
    return result
end

game.patch("GoF2Remake.Flight.PlayerTurret", "AttachAll", function(original, player, db, ship, equipment, chase)
    return use_player_mounts(original, db, ship, equipment, player, db, ship, equipment, chase)
end, "GameObject, Database, int, IList<ItemStack>, ChaseCamera")

game.patch("GoF2Remake.Flight.PlayerTurret", "BuildStatic", function(original, db, ship, equipment, model, shown)
    if equipment ~= session.Equipment then return original(db, ship, equipment, model, shown) end
    return use_player_mounts(original, db, ship, equipment, db, ship, equipment, model, shown)
end, "Database, int, IList<ItemStack>, Transform, ModShipKits.Build")

local function extend_turret_mounts(mounts, scope)
    local db, ship = scope.db, scope.ship
    local slots = kit_rules.Slots(db:Ship(ship))
    if not slots then return mounts end

    local target = slots.turret
    local equipment = scope.equipment
    for i = 0, (equipment and equipment.Count or 0) - 1 do
        local stack = game.get(equipment, i)
        local item = stack and stack.builtIn and db:Item(stack.item)
        if item and item.TypeId == 2 then target = target + 1 end
    end

    local stock_count = mounts.Count
    if stock_count >= target then return mounts end

    -- Use a top-side turret as the reference when present, otherwise infer
    -- the roof height and width from the ship's existing gun/exhaust points.
    local base_x, base_y, base_z = 0, 150, 0
    local spacing = 220
    for i = 0, stock_count - 1 do
        local pos = game.get(mounts, i).position_engine
        if pos and pos[3] and pos[2] >= base_y then
            base_x, base_y, base_z = pos[1], pos[2], pos[3]
        end
    end
    for kind = 0, 3 do
        if kind ~= 2 then
            local anchors = db:MountsOf(ship, kind)
            for i = 0, anchors.Count - 1 do
                local pos = game.get(anchors, i).position_engine
                if pos and pos[3] then
                    spacing = math.max(spacing, math.floor(math.abs(pos[1]) / 3))
                    base_y = math.max(base_y, pos[2] + 130)
                end
            end
        end
    end

    -- MountsOf returns a new list for turret mounts, also for kit ships.
    -- Keep the authored mounts in order so slot positions stay stable.
    for n = 1, target - stock_count do
        local row = math.floor((n - 1) / 2) + 1
        local side = n % 2 == 1 and -1 or 1
        local mount = weapon_mount.__new()
        mount.slotType = 2
        mount.position_engine = { base_x + side * spacing * row, base_y, base_z + (row - 1) * spacing }
        mounts:Add(mount)
    end
    return mounts
end

game.patch("GoF2Remake.Data.Database", "MountsOf", function(original, db, ship, kind)
    local mounts = original(db, ship, kind)
    local scope = mounting_player_turrets
    if kind ~= 2 or not scope or scope.ship ~= ship or scope.db ~= db then return mounts end
    return extend_turret_mounts(mounts, scope)
end, "int, int")

game.patch("GoF2Remake.Modding.ModShipKits", "MountsShown", function(original, db, ship, kind, shown)
    local mounts = original(db, ship, kind, shown)
    local scope = mounting_player_turrets
    if kind ~= 2 or not scope or scope.ship ~= ship or scope.db ~= db then return mounts end
    return extend_turret_mounts(mounts, scope)
end, "Database, int, int, ModShipKits.Build")
