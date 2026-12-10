local workshop = KaamoWorkshop
local session = game.type("GoF2Remake.Data.Session")
local club = game.type("GoF2Remake.Data.KaamoClub")
local agent_type = game.type("GoF2Remake.Data.Agent")
local agent_offer = game.type("GoF2Remake.Data.AgentOffer")
local generator = game.type("GoF2Remake.Data.AgentGenerator")
local vector = game.type("UnityEngine.Vector3")
local level_type = "GoF2Remake.World.StationLevel"

-- Kaamo's Midorian lounge: left counter, front of the aisle, right seats.
local identities = {
    [38001] = { race = 0, male = false, zh = "凯拉·温", en = "Kyra Venn", feet = vector.__new(34, -1.05, -24) },
    [38002] = { race = 1, male = true, zh = "鲁克特", en = "Rukkt", feet = vector.__new(82, -4, -8) },
    [38003] = { race = 2, male = true, zh = "萨里克·纳尔", en = "Sarik Nal", feet = vector.__new(124, -1.12, 4) }
}
local offers_by_id = {}
for _, offer in ipairs(workshop.offers) do offers_by_id[offer.id] = offer end
local active_agents = {}

local function mechanic_offer(agent)
    if agent and active_agents[agent.sellMod] == agent then
        return offers_by_id[agent.sellMod]
    end
end

KaamoMechanics = { offer = mechanic_offer }

local function new_mechanic(offer)
    local identity = identities[offer.id]
    local agent = agent_type.__new()
    agent.station = club.Station
    agent.storyIndex = -1
    agent.offer = agent_offer.SmallTalk
    agent.sellMod = offer.id
    agent.name = workshop.text(identity.zh, identity.en)
    agent.race = identity.race
    agent.male = identity.male
    agent.known = true
    agent.portrait = generator.CreatePortrait(agent.male, agent.race)
    return agent
end

local reserved_slot

game.patch(level_type, "SlotFeet", function(original, level, slot)
    local current = reserved_slot
    if current and current.level == level and slot == current.index then
        return current.feet
    end
    return original(level, slot)
end, "int")

local function add_mechanic(level, offer)
    local agent = new_mechanic(offer)
    if game.call(level, "AddVisitor", agent) then
        active_agents[offer.id] = agent
    else
        game.log("Kaamo workshop could not place technician " .. offer.id)
    end
end

game.patch(level_type, "BuildBar", function(original, level)
    original(level)
    local station = level.Station
    if not station or station.index ~= club.Station or not workshop.deployed() or not club.Owned
        or session.CampaignMission <= 16 then return end

    local native = game.field(level, "slotTaken")
    if not native then return end
    local custom = game.field(level, "customBar")
    if custom or level.BarRace ~= 3 then
        for _, offer in ipairs(workshop.offers) do add_mechanic(level, offer) end
        return
    end

    -- Native spawning picks a random free slot. Offer one temporary slot at a
    -- time so each technician gets their own position after the stock visitors.
    local reserved = {}
    for slot = 1, #native do reserved[slot] = true end
    reserved[#native + 1] = false
    local previous = reserved_slot
    local current = { level = level, index = #native }
    local ok, failure = pcall(function()
        reserved_slot = current
        for _, offer in ipairs(workshop.offers) do
            current.feet = identities[offer.id].feet
            game.setField(level, "slotTaken", reserved)
            add_mechanic(level, offer)
        end
    end)
    reserved_slot = previous
    game.setField(level, "slotTaken", native)
    if not ok then game.log("Kaamo workshop visitor placement failed: " .. tostring(failure)) end
end)
