local crew = game.type("GoF2Remake.Data.Crew")
local session = game.type("GoF2Remake.Data.Session")
local net_session = game.type("GoF2Remake.Data.NetSession")
local cheats = game.type("GoF2Remake.Data.Cheats")
local story = game.type("GoF2Remake.Data.Story")
local club = game.type("GoF2Remake.Data.KaamoClub")
local hangar_type = "GoF2Remake.Data.Hangar"
local result = game.type(hangar_type .. ".Result")
local stored_ship = game.type("GoF2Remake.Data.StoredShip")
local tab_type = game.type("GoF2Remake.UI.HangarWindow.Tab")
local pending_keep

local function crew_context(screen, member)
    if not screen or not screen.IsOpen or not member or member.id <= 0 or member.ship < 0
        or not crew.Enabled or not story.HangarUnlocked or net_session.SessionGame or game.multiplayer() ~= "none"
        or crew.EditingMember ~= member or crew.CargoPartner or not session.CrewMembers:Contains(member)
        or game.field(screen, "Picked") ~= member then return end

    local menu = game.field(screen, "menu")
    local level = game.field(screen, "level")
    if not menu or not level or menu.IsDialogOpen or game.field(menu, "ArrivalPending") then return end
    local window = game.field(menu, "hangarWindow")
    if window and not window.IsOpen then return window, level end
end

local function dealer_context(screen, member)
    local window, level = crew_context(screen, member)
    if not window then return end
    local station, stock = level.Station, level.Stock
    if not station or club.StorageAt(station.index) or not stock or not stock.ships then return end

    for i = 0, stock.ships.Count - 1 do
        local ship = game.get(stock.ships, i)
        if ship ~= member.ship and level.Database:Ship(ship) then return window end
    end
end

local function enter(screen, member, window, tab)
    -- The selected Crew card already holds the pilot's hull in the native preview.
    -- Equip keeps it there and routes purchases through the normal hangar flow.
    game.call(screen, "Equip")
    if not window.IsOpen or window.EquippingMember ~= member then return false end
    if tab == tab_type.Ships and not window.VipTools then tab = tab_type.Shop end
    if tab then window:SetTab(tab) end
    return true
end

UnlimitedCrewPurchase = {
    available = function(screen, member)
        return dealer_context(screen, member) ~= nil
    end,
    open = function(screen, member)
        local window = dealer_context(screen, member)
        return window ~= nil and enter(screen, member, window, tab_type.Shop)
    end,
    openEquip = function(screen, member, tab)
        local window = crew_context(screen, member)
        return window ~= nil and enter(screen, member, window, tab)
    end
}

local function active_dealer(hangar)
    local member = crew.EditingMember
    if not crew.Enabled or not crew.Editing or not member or member.id <= 0 or crew.CargoPartner
        or not story.HangarUnlocked or net_session.Active or net_session.SessionGame or game.multiplayer() ~= "none"
        or not session.CrewMembers:Contains(member) or hangar.Storage or hangar.TransferTo or not club.HasStorage then return end

    local level = game.station()
    local station = level and level.Station
    if not station or station.index ~= hangar.Station or level.Stock ~= hangar.Stock then return end
    local scene = game.scene()
    if scene == "Space" then
        local space = game.space()
        if not level.DockedInOrbit or not space or not space.DockedInOrbit then return end
    elseif scene ~= "Station" then return end

    local menu = game.findOne("GoF2Remake.UI.StationMenu")
    local window = menu and game.field(menu, "hangarWindow")
    if not window or not window.IsOpen or window.EquippingMember ~= member
        or game.field(window, "level") ~= level or game.field(window, "hangar") ~= hangar
        or game.field(window, "tab") ~= tab_type.Shop then return end
    return member, level
end

local function offer(hangar, level, ship)
    if ship == session.ShipIndex then return result.SameShip end
    local ships = hangar.Stock.ships
    if not ships or not ships:Contains(ship) or not level.Database:Ship(ship)
        or not level.Database:Ship(session.ShipIndex) then return result.NoStock end
    return result.Ok
end

game.patch(hangar_type, "CanKeepAndBuyShip", function(original, hangar, ship)
    local allowed, need = original(hangar, ship)
    if allowed ~= result.AlreadyStored then return allowed, need end
    local member, level = active_dealer(hangar)
    if not member or club.Home < 0 or not club.Ships then return allowed, need end
    local current = offer(hangar, level, ship)
    if current ~= result.Ok then return current, 0 end
    -- The duplicate check runs before the native full-price affordability check.
    local cost = cheats.FreeShopping and 0 or hangar:BuyShipPrice(ship)
    if session.Credits < cost then return result.NoCredits, cost - session.Credits end
    return result.Ok, 0
end)

game.patch(hangar_type, "KeepAndBuyShip", function(original, hangar, ship, move_equipment)
    if pending_keep then
        if pending_keep.entered or pending_keep.hangar ~= hangar or pending_keep.incoming ~= ship
            or pending_keep.move_equipment ~= move_equipment then return false end
        pending_keep.entered = true
        return original(hangar, ship, move_equipment)
    end

    local member, level = active_dealer(hangar)
    local outgoing = session.ShipIndex
    if not member or not club.HasShip(outgoing) then return original(hangar, ship, move_equipment) end
    local home, ships = club.Home, club.Ships
    if home < 0 or not ships or offer(hangar, level, ship) ~= result.Ok then return false end

    pending_keep = { hangar = hangar, member = member, editing = crew.Editing, move_equipment = move_equipment,
        incoming = ship, outgoing = outgoing, mods = session.ShipMods, home = home, ships = ships }
    -- game.call translates CLR exceptions so Lua can always discard the permit.
    local ok, bought = pcall(game.call, hangar, "KeepAndBuyShip", ship, move_equipment)
    pending_keep = nil
    if not ok then
        game.log("Crew dealer purchase: " .. tostring(bought))
        return false
    end
    return bought
end)

game.patch(club, "Store", function(original, ship, race, mods, equipment)
    local keep = pending_keep
    if keep and keep.entered and not keep.stored and ship == keep.outgoing and race == 0 and mods == keep.mods
        and session.ShipIndex == keep.incoming
        and crew.EditingMember == keep.member and crew.Editing == keep.editing and club.Home == keep.home and club.Ships == keep.ships then
        keep.ships:Add(stored_ship.__new(ship, race, mods, equipment))
        keep.stored = true
        return true
    end
    return original(ship, race, mods, equipment)
end)
