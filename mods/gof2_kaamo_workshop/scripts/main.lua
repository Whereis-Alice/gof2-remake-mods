local session = game.type("GoF2Remake.Data.Session")
local settings = game.type("GoF2Remake.Data.Settings")
local database = game.type("GoF2Remake.Data.Database")
local club = game.type("GoF2Remake.Data.KaamoClub")
local crew = game.type("GoF2Remake.Data.Crew")
local max_level = 15
local unpriced_ship_value = 2500000
local minimum_slot_ship_value = 500000
local price_step_percent = 20
local native_price_percent = { [0] = 10, [1] = 15, [2] = 20, [3] = 10 }
local offers = {
    { id = 38001, field = "primary", cap = 4, percent = 12, zh = "主武器槽", en = "Primary weapon slot" },
    { id = 38002, field = "turret", cap = 3, percent = 16, zh = "炮塔槽", en = "Turret slot" },
    { id = 38003, field = "secondary", cap = 4, percent = 10, zh = "副武器槽", en = "Secondary weapon slot" }
}
local by_id = {}
for _, offer in ipairs(offers) do by_id[offer.id] = offer end

local function text(zh, en)
    local language = tostring(settings.Language):lower()
    if language:sub(1, 2) == "zh" then return zh end
    return en
end

local function deployed()
    return game.multiplayer() == "none" and session.KaamoUpgradesEnabled
end

local function available()
    return deployed() and game.scene() == "Station" and session.StationIndex == club.Station
        and club.Owned and session.CampaignMission > 16 and crew.Editing == nil and crew.CargoPartner == nil
end

local function apply_limit()
    if deployed() then
        session.KaamoUpgradeLimit = max_level
        session.StackKaamoUpgrades = true
    end
end

local function level(id)
    local offer = by_id[id]
    if not offer or not deployed() then return 0 end
    return math.min(offer.cap, session.ModLevel(id))
end

local function ship_value(ship)
    if ship and ship.price > 0 then return ship.price end
    return unpriced_ship_value
end

-- Each fitted rank adds one fifth of the first-rank price to the next quote.
local function linear_price(value, percent, fitted)
    return math.max(1, math.floor(value * percent * (100 + price_step_percent * fitted) / 10000))
end

local function quote(id)
    local offer = by_id[id]
    if not offer then
        return { level = 0, cap = 0, price = 0, canBuy = false, reason = text("未知改装", "Unknown upgrade") }
    end
    local fitted = level(id)
    local result = { level = fitted, cap = offer.cap, price = 0, canBuy = false, reason = "" }
    if not available() then
        result.reason = text("请在单人游戏的卡莫俱乐部改装当前飞船", "Upgrade your ship at Kaamo Club in single player")
        return result
    end
    local db = database.Shared
    local ship = db and db:Ship(session.ShipIndex)
    if not ship or not ship.slots then
        result.reason = text("当前飞船无法改装", "This ship is unavailable for upgrades")
        return result
    end
    if fitted >= offer.cap then
        result.reason = text("已达上限", "Fully upgraded")
        return result
    end
    -- Even inexpensive hulls need the same basic fitting work for a new hardpoint.
    local value = math.max(minimum_slot_ship_value, ship_value(ship))
    result.price = club.UpgradePrice(linear_price(value, offer.percent, fitted), club.Station)
    result.canBuy = session.Credits >= result.price
    if not result.canBuy then result.reason = text("信用分不足", "Insufficient credits") end
    return result
end

local function purchase(id, expected_price, expected_ship, expected_level)
    local offer = by_id[id]
    local current = quote(id)
    if not current.canBuy then return false, current.reason end
    if expected_ship ~= session.ShipIndex or expected_price ~= current.price
        or (expected_level ~= nil and expected_level ~= current.level) then
        return false, text("飞船或报价已变，请重新确认", "Ship or quote changed; review the offer again")
    end
    apply_limit()
    session.AddShipMod(id)
    local fitted = level(id)
    if fitted ~= current.level + 1 then
        return false, text("未能安装，信用分未扣除", "Upgrade was not fitted; no credits were charged")
    end
    session.AddCredits(-current.price)
    return true, text(offer.zh .. " +1（" .. fitted .. "/" .. offer.cap .. "）",
        offer.en .. " +1 (" .. fitted .. "/" .. offer.cap .. ")")
end

KaamoWorkshop = {
    available = available, deployed = deployed, offers = offers, level = level,
    quote = quote, purchase = purchase, text = text
}

game.on("gameLoaded", apply_limit)
game.on("scene", function(scene)
    if scene == "Station" or scene == "Space" then apply_limit() end
end)
if game.scene() == "Station" or game.scene() == "Space" then apply_limit() end

game.patch("GoF2Remake.Data.LoungeChat", "BaseModPrice", function(original, chat, agent)
    local percent = agent and native_price_percent[agent.sellMod]
    if not deployed() or session.StationIndex ~= club.Station or not percent then
        return original(chat, agent)
    end
    local db = database.Shared
    local fitted = math.min(max_level, session.ModLevel(agent.sellMod))
    return linear_price(ship_value(db and db:Ship(session.ShipIndex)), percent, fitted)
end, "Agent")
