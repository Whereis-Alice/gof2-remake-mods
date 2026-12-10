local crew = game.type("GoF2Remake.Data.Crew")
local session = game.type("GoF2Remake.Data.Session")
local net_session = game.type("GoF2Remake.Data.NetSession")
local story = game.type("GoF2Remake.Data.Story")
local club = game.type("GoF2Remake.Data.KaamoClub")
local tab_type = game.type("GoF2Remake.UI.HangarWindow.Tab")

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
