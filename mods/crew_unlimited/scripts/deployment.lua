local crew = game.type("GoF2Remake.Data.Crew")
local session = game.type("GoF2Remake.Data.Session")
local net_session = game.type("GoF2Remake.Data.NetSession")
local database = game.type("GoF2Remake.Data.Database")
local spawn_spec = game.type("GoF2Remake.Flight.SpawnSpec")
local npc_group = game.type("GoF2Remake.Flight.NpcGroup")
local orbit_scale = game.type("GoF2Remake.World.OrbitScale")
local vector = game.type("UnityEngine.Vector3")
local unity_object = game.type("UnityEngine.Object")

local native_limit = 3

local function available()
    return game.multiplayer() == "none" and not net_session.Active and not net_session.SessionGame and crew.Enabled
end

local function pilot_ready(member, db)
    return member and member.Paid and member.ship >= 0 and db and db:Ship(member.ship) ~= nil
end

local function roster()
    local members = {}
    local list = session.CrewMembers
    for index = 0, list.Count - 1 do
        local member = game.get(list, index)
        if member and member.id > 0 then members[member.id] = member end
    end
    return members
end

local function marks(members)
    local ids, seen = {}, {}
    local saved = game.saved.deploymentIds
    if type(saved) ~= "table" then return ids end
    for _, id in ipairs(saved) do
        if type(id) == "number" and members[id] and not seen[id] then
            ids[#ids + 1] = id
            seen[id] = true
        end
    end
    return ids
end

local function is_manual()
    return game.saved.manualDeployment == true
end

local function automatic_order(a, b)
    if a.paidMs ~= b.paidMs then return a.paidMs > b.paidMs end
    if a.Level ~= b.Level then return a.Level > b.Level end
    return a.id < b.id
end

local function plan(db)
    local picks = {}
    if not available() then return picks end
    db = db or database.Shared
    local members = roster()
    if is_manual() then
        for _, id in ipairs(marks(members)) do
            local member = members[id]
            if pilot_ready(member, db) then picks[#picks + 1] = member end
        end
    else
        for _, member in pairs(members) do
            if pilot_ready(member, db) then picks[#picks + 1] = member end
        end
        table.sort(picks, automatic_order)
        for index = #picks, native_limit + 1, -1 do picks[index] = nil end
    end
    return picks
end

local function set_manual(enabled)
    if not available() then return end
    if enabled and type(game.saved.deploymentIds) ~= "table" then
        local ids = {}
        for _, member in ipairs(plan()) do ids[#ids + 1] = member.id end
        game.saved.deploymentIds = ids
    end
    game.saved.manualDeployment = enabled and true or nil
end

local function toggle(member)
    if not member or not available() then return false end
    local members = roster()
    if members[member.id] ~= member then return false end
    set_manual(true)
    local ids = marks(members)
    for index, id in ipairs(ids) do
        if id == member.id then
            table.remove(ids, index)
            game.saved.deploymentIds = ids
            return true
        end
    end
    ids[#ids + 1] = member.id
    game.saved.deploymentIds = ids
    return true
end

UnlimitedCrewDeployment = {
    autoMax = native_limit,
    isManual = is_manual,
    setManual = set_manual,
    markedIds = function() return marks(roster()) end,
    toggle = toggle,
    plan = plan
}

local function forget(member)
    if not available() or not member or type(game.saved.deploymentIds) ~= "table" then return end
    local members = roster()
    members[member.id] = nil
    game.saved.deploymentIds = marks(members)
end

-- Crew.NextId may reuse a departed pilot's ID. A fresh hire must never inherit a mark.
game.on("crewLeft", forget)
game.on("crewDied", forget)
game.on("crewHired", forget)

local native_spawn

-- This value is also shown as empty roster rows, so keep it small even though
-- the bar can keep hiring as long as the player can pay.
game.patch("GoF2Remake.Data.Crew", "get_FreeSlots", function(original)
    if available() then return native_limit end
    return original()
end)

local function restore_contract(spawn)
    if spawn.hired then
        session.Wingmen = spawn.hired
        spawn.hired = nil
    end
end

game.patch("GoF2Remake.Data.Crew", "Flying", function(original)
    local spawn = native_spawn
    local picks = spawn and spawn.picks
    if not picks then return original() end

    -- SpawnWingmen has already taken its local copy of Session.Wingmen.
    -- Restore the real contract now, before any ship is created.
    spawn.picks = nil
    restore_contract(spawn)
    local list = original()
    list:Clear()
    for index = 1, math.min(native_limit, #picks) do list:Add(picks[index]) end
    return list
end)

local function wing_position(lead, slot, spread, launching)
    local x, y, z = 0, -50, -120
    if slot > native_limit then
        -- Put each pair in a progressively wider row behind the native wing.
        -- Distances are Unity metres and grow in both width and depth.
        local pair = math.floor((slot - native_limit - 1) / 2)
        local row = math.floor((math.sqrt(8 * pair + 1) - 1) / 2)
        local lane = pair - row * (row + 1) / 2
        local side = slot % 2 == 0 and -1 or 1
        x = side * (lane + 1) * (launching and 140 or 280)
        y = -(1 + row % 2) * (launching and 30 or 60)
        z = launching and (-180 - row * 150 - lane * 35) or (-260 - row * 220 - lane * 60)
    end

    local p, r, u, f = lead.position, lead.right, lead.up, lead.forward
    x, y, z = x * spread, y * spread, z * spread
    return vector.__new(
        p.x + r.x * x + u.x * y + f.x * z,
        p.y + r.y * x + u.y * y + f.y * z,
        p.z + r.z * x + u.z * y + f.z * z)
end

game.patch("GoF2Remake.World.NpcShip", "FormUpOn", function(original, ship, lead, spread)
    local slot = ship.CrewPilot and game.field(ship, "wingSlot")
    -- The native formation already places slots 0 through 3.
    if not slot or slot <= native_limit or not available() then return original(ship, lead, spread) end
    game.setField(ship, "targetPos", wing_position(lead, slot, spread, false))
    game.setField(ship, "followingWaypoint", true)
end, "Transform, float")

local function add_shield(db, member, spec)
    -- Crew.Shield returns a C# ValueTuple, which the script bridge cannot pass through.
    local gear = member.equipment
    for index = 0, gear.Count - 1 do
        local item = db:Item(game.get(gear, index).item)
        if item and item.categoryId == 9 then
            spec.shield = 2 * item:Attr(18)
            spec.shieldRechargeMs = math.max(5000, item:Attr(19))
            return
        end
    end
end

local function rollback_ships(ships, before)
    -- Traffic.Create adds the object before completing its setup, including
    -- attached turrets. Remove the objects appended by the failed call.
    for index = ships.Count - 1, before, -1 do
        local ship = game.get(ships, index)
        ships:RemoveAt(index)
        if ship then unity_object.Destroy(ship.gameObject) end
    end
end

local function add_pilot(traffic, player, db, flying, member, unarmed)
    local ships = traffic.Ships
    local before = ships.Count
    local slot = flying.Count
    local ok, failure = pcall(function()
        local spec = spawn_spec.__new()
        spec.group = npc_group.Wingman
        spec.race, spec.ship, spec.name = member.race, member.ship, member.name
        spec.alwaysFriend, spec.noLoot = true, true
        spec.position = orbit_scale.ToGame(wing_position(player, slot, 1, true))
        spec.hitpoints = game.call(crew, "Hull", db, member)
        spec.turretItems = game.call(crew, "Turrets", db, member)
        if unarmed then spec.turretItems:Clear() end
        add_shield(db, member, spec)

        -- game.call turns CLR target exceptions into Lua errors, so pcall
        -- can roll back Traffic's partly created ships.
        local ship = game.call(traffic, "SpawnShip", spec)
        ship.transform.rotation = player.rotation
        game.call(ship, "MakeWingman", slot, not unarmed)
        game.call(ship, "MakeCrew", member)
        flying:Add(member)
    end)
    if ok then return end

    rollback_ships(ships, before)
    for index = flying.Count - 1, slot, -1 do flying:RemoveAt(index) end
    game.log("Unlimited Crew could not launch " .. tostring(member.name) .. ": " .. tostring(failure))
end

game.patch("GoF2Remake.World.Traffic", "SpawnWingmen", function(original, traffic, player, unarmed)
    if native_spawn or not available() or not player then return original(traffic, player, unarmed) end
    local db = game.field(traffic, "db") or database.Shared
    local picks = plan(db)
    if #picks == 0 then
        -- No permanent pilot picked: keep the hired-gun contract, but block
        -- the vanilla automatic permanent crew selection when in manual mode.
        if not is_manual() then return original(traffic, player, unarmed) end
    end

    -- Keep the native mission checks and its first three formation slots.
    -- Re-enter through game.call so even a CLR exception can be caught and
    -- the contract and any partial spawns can be restored.
    local ships, flying = traffic.Ships, traffic.FlyingCrew
    local before = ships.Count
    local previous_crew = flying:GetRange(0, flying.Count)
    local spawn = { picks = picks }
    local hired = session.Wingmen
    if #picks > 0 and hired and hired.Count > 0 then
        local empty = hired:GetRange(0, 0)
        spawn.hired = hired
        session.Wingmen = empty
    end
    native_spawn = spawn
    local ok, failure = pcall(game.call, traffic, "SpawnWingmen", player, unarmed)
    native_spawn = nil
    restore_contract(spawn)
    if not ok then
        local spawned = ships.Count > before
        rollback_ships(ships, before)
        flying:Clear()
        for index = 0, previous_crew.Count - 1 do flying:Add(game.get(previous_crew, index)) end
        if spawned then pcall(game.call, traffic, "ConnectPlayers", -99) end
        game.log("Unlimited Crew could not launch the native formation: " .. tostring(failure))
        return
    end
    if #picks <= native_limit then return end

    if flying.Count ~= native_limit then return end
    for index = 1, native_limit do
        if game.get(flying, index - 1) ~= picks[index] then return end
    end
    local before_extras = ships.Count
    for index = native_limit + 1, #picks do
        add_pilot(traffic, player, db, flying, picks[index], unarmed)
    end
    if ships.Count > before_extras then
        local connected, problem = pcall(game.call, traffic, "ConnectPlayers", -99)
        if not connected then
            rollback_ships(ships, before_extras)
            for index = flying.Count - 1, native_limit, -1 do flying:RemoveAt(index) end
            pcall(game.call, traffic, "ConnectPlayers", -99)
            game.log("Unlimited Crew could not connect the extended formation: " .. tostring(problem))
        end
    end
end, "Transform, bool")
