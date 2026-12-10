local crew = game.type("GoF2Remake.Data.Crew")
local session = game.type("GoF2Remake.Data.Session")
local net_session = game.type("GoF2Remake.Data.NetSession")
local story = game.type("GoF2Remake.Data.Story")
local club = game.type("GoF2Remake.Data.KaamoClub")
local settings = game.type("GoF2Remake.Data.Settings")
local localization = game.type("GoF2Remake.Data.Localization")

local function text(zh, en)
    return localization.Language:sub(1, 2) == "zh" and zh or en
end

local function available()
    return game.multiplayer() == "none" and not net_session.Active and not net_session.SessionGame and crew.Enabled
end

local function records()
    local saved = game.saved.recovery
    if type(saved) == "table" then return saved end
end

local function incident_for(member, saved)
    if not member or member.id <= 0 or not saved then return end
    local incident = saved[tostring(member.id)]
    if type(incident) == "table" and (incident.state == "missing" or incident.state == "repair")
        and incident.voice == member.voice and incident.name == member.name
        and incident.race == member.race and incident.male == member.male then
        return incident
    end
end

local function status(member)
    local incident = incident_for(member, records())
    if incident and available() then return incident.state end
end

local function forget(member)
    local saved = records()
    if not member or not saved then return end
    saved[tostring(member.id)] = nil
    if not next(saved) then game.saved.recovery = nil end
end

game.on("crewHired", forget)
game.on("crewLeft", forget)
game.on("crewDied", forget)

local flight
local orbit_dock

game.on("space", function(level)
    flight, orbit_dock = level, nil
end)

game.on("gameLoaded", function()
    flight, orbit_dock = nil, nil
    local saved = records()
    if not saved then return end
    local current = {}
    local members = session.CrewMembers
    for index = 0, members.Count - 1 do
        local member = game.get(members, index)
        local incident = incident_for(member, saved)
        if incident then current[tostring(member.id)] = incident end
    end
    game.saved.recovery = next(current) and current or nil
end)

local function dock_with_hangar()
    if not story.HangarUnlocked then return end
    local scene = game.scene()
    if scene ~= "Station" and scene ~= "Space" then return end
    local dock = game.station()
    if not dock or not dock.Station or not dock.Stock or not dock.Database
        or dock.Station.index ~= session.StationIndex or game.field(dock, "Evacuated") then return end
    if scene == "Space" then
        local orbit = game.space()
        if not dock.DockedInOrbit or not orbit or not orbit.DockedInOrbit then return end
    end
    return dock
end

local function quote(member)
    if not member or not available() or not session.CrewMembers:Contains(member) then
        return nil, text("飞行员已不在机组名单中。", "This pilot is no longer on the crew roster.")
    end
    local incident = incident_for(member, records())
    if not incident then
        return nil, text("这名飞行员的舰船无需整备。", "This pilot's ship does not need a refit.")
    end
    if incident.state == "missing" then
        return nil, text("请先停靠空间站，等待搜救队接回飞行员。", "Dock at a station so the rescue team can recover the pilot.")
    end
    local dock = dock_with_hangar()
    if not dock then
        return nil, text("请停靠有机库服务的空间站。", "Dock at a station with hangar services.")
    end
    local hull = member.ship >= 0 and dock.Database:Ship(member.ship)
    if not hull then
        return nil, text("机库找不到这艘船的舰型资料。", "The hangar cannot find the plans for this hull.")
    end
    local rate = dock.Station.index == club.Station and club.Owned and 8 or 12
    local price = math.max(1000, math.ceil(hull.price * rate / 100))
    return { price = price, station = dock, member = member, ship = member.ship, incident = incident }
end

local function repair(member, accepted)
    local current, reason = quote(member)
    if not current then return false, reason end
    if type(accepted) ~= "table" or accepted.member ~= current.member
        or accepted.station ~= current.station or accepted.ship ~= current.ship
        or accepted.incident ~= current.incident or accepted.price ~= current.price
        or crew.Editing or crew.CargoPartner then
        return false, text("整备条件已变，请重新确认报价。", "The refit conditions have changed. Review the new quote.")
    end
    if session.Credits < current.price then
        return false, text("信用点不足，舰船仍在等待整备。", "Insufficient credits. The ship is still waiting for a refit.")
    end
    local line = member.paidMs > 0 and text("%s 的舰船已整备完毕，可以再次出航。",
        "%s's ship has been refitted and is ready to fly again.")
        or text("%s 的舰船已整备完毕。续约后即可随队出航。",
            "%s's ship has been refitted. Extend their contract to bring them back on patrol.")
    local message = string.format(line, member.name)
    session.Credits = session.Credits - current.price
    forget(member)
    return true, message
end

CrewRecovery = { status = status, quote = quote, repair = repair }

local checking_contracts
local function check_contracts(method, ...)
    local previous = checking_contracts
    checking_contracts = method
    local ok, result = pcall(game.call, crew, method, ...)
    checking_contracts = previous
    return ok, result
end

game.patch("GoF2Remake.Data.CrewMember", "get_Paid", function(original, member)
    if status(member) then return checking_contracts ~= nil end
    return original(member)
end)

game.patch("GoF2Remake.World.Traffic", "TickCrew", function(original, traffic, dt_ms)
    if not records() or not available() then return original(traffic, dt_ms) end
    -- Call the native clock through the exception-safe bridge. Recovery pilots
    -- are off the flying list, and their contract is paused by the paid check.
    local ok, levelled = check_contracts("Tick", dt_ms, traffic.FlyingCrew)
    if not ok then
        game.log("Crew rescue could not update flight clocks: " .. tostring(levelled))
        return
    end
    if not levelled or levelled.Count == 0 then return end
    local wingmen = traffic.LivingWingmen
    for index = 0, wingmen.Count - 1 do
        local wingman = game.get(wingmen, index)
        if wingman.CrewPilot and levelled:Contains(wingman.CrewPilot) then
            local said, problem = pcall(game.call, wingman, "CrewLevelUp")
            if not said then game.log("Crew level-up radio unavailable: " .. tostring(problem)) end
        end
    end
end)

game.patch(crew, "DockingNotices", function(original, db)
    if checking_contracts == "DockingNotices" then return original(db) end
    local saved = records()
    if not saved or not available() then return original(db) end
    local hidden = {}
    local members = session.CrewMembers
    for index = 0, members.Count - 1 do
        local member = game.get(members, index)
        if incident_for(member, saved) and not member.lowPaySaid then
            hidden[#hidden + 1] = member
            member.lowPaySaid = true
        end
    end
    local ok, result = check_contracts("DockingNotices", db)
    for _, member in ipairs(hidden) do member.lowPaySaid = false end
    if not ok then
        game.log("Crew rescue could not display contract notices: " .. tostring(result))
        return {}
    end
    return result
end)

game.patch(crew, "BeginEdit", function(original, db, member)
    if status(member) then
        if crew.Editing then crew.EndEdit() end
        return
    end
    return original(db, member)
end)

game.patch("GoF2Remake.World.NpcShip", "CrewDied", function(original, ship)
    local member = ship.CrewPilot
    if not member or member.id <= 0 or not available() or not session.CrewMembers:Contains(member) then
        return original(ship)
    end
    local saved = records() or {}
    if incident_for(member, saved) then return end
    local traffic = game.field(ship, "traffic")
    if not traffic then return original(ship) end

    local dropped = crew.Dropped(member, settings.CrewCargoDrop)
    local lost = crew.HoldLoad(member)
    for index = 0, dropped.Count - 1 do lost = lost - game.get(dropped, index).amount end
    if dropped.Count > 0 then ship:SetLoot(dropped) end
    traffic.FlyingCrew:Remove(member)
    if member.cargo then member.cargo:Clear() end
    saved[tostring(member.id)] = {
        state = "missing", voice = member.voice, name = member.name, race = member.race, male = member.male
    }
    game.saved.recovery = saved

    -- Reuse the native urgent radio slot after committing recovery. A radio failure
    -- must not fall through to the permanent-death hook.
    local call = text("我已弹射，救生舱信标已开启！", "I've ejected. Escape beacon is transmitting!")
    local ok, problem = pcall(game.call, traffic, "CrewDeath", member, call, "", member.portrait)
    if not ok then
        game.log("Crew rescue radio unavailable: " .. tostring(problem))
        game.message(member.name .. "  " .. call)
    end
    if lost > 0 then
        game.message(string.format(text("%s 的舰船损失了 %d 吨货物。",
            "%s's ship lost %d t of cargo."), member.name, lost))
    end
end)

game.patch("GoF2Remake.World.SpaceLevel", "DockInOrbit", function(original, orbit)
    original(orbit)
    -- An additive station scene can also be opened by loading a docked save.
    -- Only accept a docking from a flight level that has finished building.
    if flight == orbit and orbit.DockedInOrbit then orbit_dock = orbit end
end)

game.patch(story, "OnDocked", function(original, db, station, stock)
    local arrived = not session.ArrivedByLoad and station == session.StationIndex
        and (session.DockedFromSpace or (orbit_dock and orbit_dock == game.space() and orbit_dock.DockedInOrbit))
    orbit_dock = nil
    original(db, station, stock)
    local saved = records()
    if not arrived or not saved or not available() then return end
    -- OnDocked runs before the station's autosave.
    local members = session.CrewMembers
    local recovered = {}
    for index = 0, members.Count - 1 do
        local member = game.get(members, index)
        local incident = incident_for(member, saved)
        if incident and incident.state == "missing" then
            incident.state = "repair"
            recovered[#recovered + 1] = member.name
        end
    end
    if #recovered > 0 then
        game.message(string.format(text("搜救队已接回 %s。可在机组界面办理舰船整备。",
            "Search and rescue recovered %s. Arrange the refit from the Crew screen."), table.concat(recovered, ", ")))
    end
end)
