local workshop = KaamoWorkshop
local session = game.type("GoF2Remake.Data.Session")
local localization = game.type("GoF2Remake.Data.Localization")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local ship_type = game.type("GoF2Remake.Data.ShipData")
local slots_type = game.type("GoF2Remake.Data.ShipSlots")
local offers = {}
for _, offer in ipairs(workshop.offers) do offers[offer.id] = offer end

local comparison
local gathering_details
local opening_details
local selected_hull

local function with_comparison(left, left_mods, right, right_mods, original, ...)
    local previous = comparison
    comparison = { next_side = 1, { ship = left, mods = left_mods }, { ship = right, mods = right_mods } }
    local ok, result = pcall(original, ...)
    comparison = previous
    if not ok then error(result, 0) end
    return result
end

-- The stats method has a ValueTuple list return type. Let the original
-- method build its native rows, including comparison arrows and localized names.
game.patch("GoF2Remake.UI.ItemInfo", "ShipStatsCompared", function(original, ship, price, mods, current, current_mods)
    if not workshop.deployed() then return original(ship, price, mods, current, current_mods) end
    if gathering_details then selected_hull = { hangar = gathering_details, ship = ship, mods = mods } end
    return with_comparison(ship, mods, current, current_mods, original, ship, price, mods, current, current_mods)
end, "ShipData, int, IEnumerable<int>, ShipData, IEnumerable<int>")

-- ShowShip opens the full-screen information card. Its signature has only a
-- ship ID, so remember the selected physical hull from the hangar detail call.
game.patch("GoF2Remake.UI.HangarWindow", "ShowDetails", function(original, hangar)
    if not workshop.deployed() then return original(hangar) end
    if selected_hull and selected_hull.hangar == hangar then selected_hull = nil end
    local previous = gathering_details
    gathering_details = hangar
    local ok, reason = pcall(original, hangar)
    gathering_details = previous
    if not ok then error(reason, 0) end
end)

game.patch("GoF2Remake.UI.HangarWindow", "OpenInfo", function(original, hangar)
    if not workshop.deployed() then return original(hangar) end
    local previous = opening_details
    opening_details = hangar
    local ok, reason = pcall(original, hangar)
    opening_details = previous
    if not ok then error(reason, 0) end
end)

game.patch("GoF2Remake.UI.ItemInfoWindow", "ShowShip", function(original, window, db, index, price, show_price)
    if not workshop.deployed() then return original(window, db, index, price, show_price) end
    local ship = db:Ship(index)
    if not ship then return original(window, db, index, price, show_price) end
    local current = db:Ship(session.ShipIndex)
    local from_hangar = opening_details and selected_hull and selected_hull.hangar == opening_details
        and selected_hull.ship and selected_hull.ship.index == index
    local mods
    if from_hangar then
        mods = selected_hull.mods
    elseif show_price and index == session.ShipIndex then
        mods = session.ShipMods
    end

    -- The info card reads the current ship first, the inspected ship second.
    with_comparison(current, session.ShipMods, ship, mods, original, window, db, index, price, show_price)
    local native_mods = index == session.ShipIndex and session.ShipMods or nil
    if mods ~= native_mods then item_info.FillModLines(game.field(window, "modLines"), mods) end
end, "Database, int, int, bool")

game.on("scene", function() selected_hull = nil end)

local function fitted(mods, offer)
    if mods == nil then return 0 end
    return math.min(offer.cap, session.ModLevel(mods, offer.id))
end

game.patch("GoF2Remake.Modding.ModShipKits", "Effective", function(original, ship)
    local side = comparison and comparison[comparison.next_side]
    if not side or side.ship ~= ship then return original(ship) end
    comparison.next_side = comparison.next_side + 1
    if not ship then return original(ship) end

    -- Suppress the current hull's flight/hangar bonus while obtaining the
    -- base kit stats. The per-hull lists below determine both sides of the UI.
    local previous = workshop.stats_base_ship
    workshop.stats_base_ship = ship
    local ok, effective = pcall(original, ship)
    workshop.stats_base_ship = previous
    if not ok then error(effective, 0) end
    if not effective or not effective.slots then return effective end

    local primary = fitted(side.mods, offers[38001])
    local turret = fitted(side.mods, offers[38002])
    local secondary = fitted(side.mods, offers[38003])
    if primary == 0 and turret == 0 and secondary == 0 then return effective end

    local base = effective.slots
    local slots = slots_type.__new()
    slots.primary = base.primary + primary
    slots.turret = base.turret + turret
    slots.secondary = base.secondary + secondary
    slots.equipment = base.equipment

    local details = ship_type.__new()
    details.index = effective.index
    details.name = effective.name
    details.description = effective.description
    details.price = effective.price
    details.armor = effective.armor
    details.cargo = effective.cargo
    details.handling = effective.handling
    details.handlingMultiplier = effective.handlingMultiplier
    details.slots = slots
    return details
end, "ShipData")

game.patch("GoF2Remake.UI.ItemInfo", "ModLine", function(original, id, level)
    local offer = offers[id]
    if not offer or not workshop.deployed() then return original(id, level) end
    level = math.min(level, offer.cap)
    local name = workshop.text(offer.zh, offer.en)
    local line = workshop.text("已安装 卡莫俱乐部 " .. name .. "升级（+" .. level .. "）",
        "Kaamo Club " .. name:lower() .. " upgrade applied (+" .. level .. ")")
    if level > 1 then
        local fallback = workshop.text("等级 {0}", "level {0}")
        local rank = localization.Extra("kaamoModLevel", fallback):gsub("{0}", tostring(level))
        line = line .. "  ·  " .. rank
    end
    return line
end, "int, int")
