local session = game.type("GoF2Remake.Data.Session")
local net = game.type("GoF2Remake.Data.NetSession")
local story = game.type("GoF2Remake.Data.Story")
local crew = game.type("GoF2Remake.Data.Crew")
local club = game.type("GoF2Remake.Data.KaamoClub")
local localization = game.type("GoF2Remake.Data.Localization")
local agent_type = game.type("GoF2Remake.Data.Agent")
local agent_offer = game.type("GoF2Remake.Data.AgentOffer")
local generator = game.type("GoF2Remake.Data.AgentGenerator")
local chat_type = game.type("GoF2Remake.Data.LoungeChat")
local choice = game.type("GoF2Remake.Data.LoungeChat.Choice")
local outcome = game.type("GoF2Remake.Data.LoungeChat.Outcome")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local element_type = game.type("UnityEngine.UIElements.VisualElement")
local label_type = game.type("UnityEngine.UIElements.Label")
local button_type = game.type("UnityEngine.UIElements.Button")
local picking = game.type("UnityEngine.UIElements.PickingMode")
local keyboard = game.type("UnityEngine.InputSystem.Keyboard")
local gamepad = game.type("UnityEngine.InputSystem.Gamepad")
local time = game.type("UnityEngine.Time")

local lounge = "GoF2Remake.UI.LoungePanel"
local station_menu = "GoF2Remake.UI.StationMenu"
-- Keep the native text and amber focus rail over a softer, translucent blue fill.
local button_background = "#234c6666"
local rotation = 30 * 60
-- Thynome, Io Ombak and Var Destro have regular recruiting posts.
-- The owner's lounge at Kaamo attracts pilots from several fleets.
local posts = { [10] = { 0, 0 }, [35] = { 0 }, [105] = { 3, 3 }, [club.Station] = { 3, 0, 2, 0 } }

local entry_button
local board

local function attached(node, parent)
    return not node.resourcesReleased and not parent.resourcesReleased and node.parent == parent
end

local function current_source(source)
    return source == entry_button and attached(source.button, source.root)
        and game.field(source.menu, "root") == source.root
end

local function current_board(view)
    return current_source(view.source) and attached(view.overlay, view.source.root)
end

local function text(zh, en)
    return localization.Language:sub(1, 2) == "zh" and zh or en
end

local function recruiting_station(panel)
    if not panel.Active or not crew.Enabled or net.SessionGame or game.multiplayer() ~= "none"
        or (not session.FreePlay and session.CampaignMission < 16) then return end
    local level = game.field(panel, "level")
    local station = level and level.Station
    local id = station and station.index
    local races = posts[id]
    if races and (id ~= club.Station or club.Owned) and story.LoungeUnlocked(id) then
        return level, id, races
    end
end

local function can_open(source)
    local menu = source.menu
    local info = menu.InfoWindow
    return not source.panel.ChatOpen and not menu.IsDialogOpen and not (info and info.IsOpen)
        and not game.field(menu, "SystemMenuOpen")
end

local function agent_for(entry, station)
    local agent = agent_type.__new()
    agent.name, agent.race, agent.male = entry.name, entry.race, entry.male
    agent.station, agent.offer = station, agent_offer.Crew
    agent.portrait, agent.crewLevel = entry.portrait, entry.level
    agent.costs = crew.HirePrice(entry.level)
    agent.crewShip = entry.ship and game.ship(entry.ship) or -1
    agent.known = entry.talked == true
    return agent
end

local function make_entry(db, station, race, now, taken_names)
    local male = race ~= 0 or math.random(100) <= 60
    local name
    for _ = 1, 8 do
        name = generator.RandomName(race, male)
        if not taken_names[name] then break end
    end
    taken_names[name] = true
    local entry = {
        name = name, race = race, male = male, portrait = generator.CreatePortrait(male, race),
        level = crew.OfferLevel(function(n) return math.random(0, n - 1) end),
        refresh = now + rotation
    }
    local ship = crew.FromAgent(db, agent_for(entry, station)).ship
    entry.ship = session.ShipRef(ship)
    return entry
end

local function roster(db, station, races)
    local saved = game.saved
    if type(saved.recruitment) ~= "table" then saved.recruitment = {} end
    local key = tostring(station)
    local entries = saved.recruitment[key]
    if type(entries) ~= "table" then
        entries = {}
        saved.recruitment[key] = entries
    end

    local names, now = {}, session.PlaySeconds
    for i = 0, session.CrewMembers.Count - 1 do
        local member = game.get(session.CrewMembers, i)
        if member then names[member.name] = true end
    end
    for i = 1, #races do
        local entry = entries[i]
        if entry and not entry.hired and now < entry.refresh then names[entry.name] = true end
    end
    for i, race in ipairs(races) do
        local entry = entries[i]
        if not entry or now >= entry.refresh then entries[i] = make_entry(db, station, race, now, names) end
    end
    return entries, saved
end

local function close_board()
    local view = board
    board = nil
    if view and attached(view.overlay, view.source.root) then view.overlay:RemoveFromHierarchy() end
end

local function remove_entry()
    local source = entry_button
    -- Scene notifications can arrive after PanelRenderer has already released the tree.
    entry_button = nil
    close_board()
    if source and attached(source.button, source.root) then source.button:RemoveFromHierarchy() end
end

local function inspect_candidate(view, index)
    local entry = view.entries[index]
    if game.saved ~= view.saved or entry.hired or not recruiting_station(view.source.panel) then return end
    local agent = agent_for(entry, view.station)
    local chat = chat_type.__new(view.db, agent, view.station, nil)
    chat:Start()
    entry.talked = true

    local menu = view.source.menu
    local result = chat:Choose(choice.Okay)
    if result ~= outcome.Confirm then
        if result == outcome.Refused then menu:ShowToast(chat.RefusalText, false) end
        return
    end

    close_board()
    menu:ShowDialog(chat.Text .. "\n\n" .. chat.ConfirmText, function()
        if not current_source(view.source) or game.saved ~= view.saved or view.entries[index] ~= entry or entry.hired then return end
        local live_level, live_station = recruiting_station(view.source.panel)
        if live_station ~= view.station or live_level.Database ~= view.db then return end
        local confirmed = chat:Choose(choice.Okay)
        if confirmed ~= outcome.Confirm then
            if confirmed == outcome.Refused then menu:ShowToast(chat.RefusalText, false) end
            return
        end
        chat:Confirm()
        if agent.accepted then
            entry.hired = true
            entry.refresh = session.PlaySeconds + rotation
            if current_source(view.source) then
                menu:RefreshCredits()
                menu:ShowToast(text(entry.name .. " 已签约。可在机库的船员页查看。", entry.name .. " joined your crew. See the Crew page in the hangar."), false)
            end
        end
    end, false)
end

local function label(parent, caption, size, color)
    local node = label_type.__new(caption)
    node.pickingMode = picking.Ignore
    game.style(node, { fontSize = size, color = color, whiteSpace = "Normal" })
    parent:Add(node)
    return node
end

local function invoke(view, index)
    if board ~= view or view.frame == time.frameCount or not current_board(view) then return end
    view.frame = time.frameCount
    view.source.menu:PlayRelease()
    view.actions[index]()
end

local function add_button(view, parent, caption, action)
    local index = #view.buttons + 1
    local node = button_type.__new(function() invoke(view, index) end)
    node.text = caption
    node:AddToClassList("station-button")
    node:AddToClassList("gof-semibold")
    game.style(node, { minHeight = 44, marginTop = 7, whiteSpace = "Normal", backgroundColor = button_background })
    view.buttons[index], view.actions[index] = node, action
    parent:Add(node)
    return node
end

local function open_board(source)
    if board or not current_source(source) or not can_open(source) then return end
    local level, station, races = recruiting_station(source.panel)
    if not level then return end
    local entries, saved = roster(level.Database, station, races)
    local overlay, pane = element_type.__new(), element_type.__new()
    overlay.name = "crew-services-recruitment"
    game.style(overlay, { position = "Absolute", left = 0, top = 0, right = 0, bottom = 0,
        alignItems = "Center", justifyContent = "Center", backgroundColor = "#040a12a8" })
    game.style(pane, { width = "85%", maxWidth = 690, paddingLeft = 22, paddingRight = 22,
        paddingTop = 18, paddingBottom = 18, backgroundColor = "#0c1d2bec",
        borderBottomWidth = 2, borderBottomColor = "#32849f" })
    overlay:Add(pane)
    local header = label(pane, text("船员招募", "Crew Recruitment"), 26, "#eaf8ff")
    header:AddToClassList("gof-semibold")
    label(pane, text("选择飞行员，查看飞船与签约条件。", "Select a pilot to review their ship and contract."), 17, "#a5bdcf")
    local view = { source = source, db = level.Database, station = station, entries = entries, saved = saved,
        overlay = overlay, buttons = {}, actions = {}, selected = 1, frame = time.frameCount }
    for i, entry in ipairs(entries) do
        if not entry.hired then
            local agent = agent_for(entry, station)
            local ship = crew.FromAgent(view.db, agent).ship
            local index = i
            local caption = entry.name .. "  ·  " .. text("等级 ", "Level ") .. entry.level
                .. "\n" .. item_info.ShipName(ship) .. "  ·  " .. item_info.Credits(agent.costs)
            add_button(view, pane, caption, function() inspect_candidate(view, index) end)
        end
    end
    if #view.buttons == 0 then
        label(pane, text("本轮飞行员已签约。晚些时候再来看看。", "This roster has signed on. Check back later."), 18, "#a5bdcf")
    end
    add_button(view, pane, text("返回", "Back"), close_board)
    source.root:Add(overlay)
    board = view
    view.buttons[1]:Focus()
end

local function sync_entry(panel)
    local root, menu = game.field(panel, "root"), game.field(panel, "menu")
    if not root or root.resourcesReleased or not menu or game.field(menu, "root") ~= root then return end
    remove_entry()
    if not recruiting_station(panel) then return end
    local source = { panel = panel, root = root, menu = menu }
    local button = button_type.__new(function()
        if not current_source(source) then return end
        menu:PlayRelease()
        open_board(source)
    end)
    button.name = "crew-services-recruitment-button"
    button.text = text("船员招募", "Crew Recruitment")
    button.tooltip = text("船员招募 · R / 左摇杆按下", "Crew Recruitment · R / L3")
    button.focusable = false
    button:AddToClassList("station-button")
    button:AddToClassList("gof-semibold")
    game.style(button, { position = "Absolute", left = 260, bottom = 40, width = 210, height = 56,
        backgroundColor = button_background })
    root:Add(button)
    source.button = button
    entry_button = source
end

local function pressed(control)
    return control and control.wasPressedThisFrame
end

local function board_input(view, kb, pad)
    if pressed(kb and kb.escapeKey) or pressed(pad and pad.buttonEast) then
        close_board()
        return
    end
    local dpad = pad and pad.dpad
    local up = pressed(kb and kb.upArrowKey) or pressed(dpad and dpad.up)
    local down = pressed(kb and kb.downArrowKey) or pressed(dpad and dpad.down)
    if up or down then
        view.selected = (view.selected - 1 + (up and -1 or 1)) % #view.buttons + 1
        view.buttons[view.selected]:Focus()
    end
    if pressed(kb and kb.enterKey) or pressed(kb and kb.numpadEnterKey) or pressed(pad and pad.buttonSouth) then
        invoke(view, view.selected)
    end
end

game.patch(lounge, "OnViewChanged", function(original, panel)
    original(panel)
    sync_entry(panel)
end)

game.patch(lounge, "RefreshTexts", function(original, panel)
    original(panel)
    if entry_button and entry_button.panel == panel then sync_entry(panel) end
end)

game.patch(station_menu, "OnNavigate", function(original, menu, move)
    if not board or board.source.menu ~= menu or not current_board(board) then return original(menu, move) end
    move:StopPropagation()
    local focus = board.source.root.focusController
    if focus then focus:IgnoreEvent(move) end
end)

game.patch(station_menu, "Update", function(original, menu)
    local source = entry_button
    if source and source.menu == menu then
        if not current_source(source) or not recruiting_station(source.panel) then
            remove_entry()
        elseif not can_open(source) then
            close_board()
        else
            local kb, pad = keyboard.current, gamepad.current
            if board and not attached(board.overlay, source.root) then close_board() end
            if board then return board_input(board, kb, pad) end
            if pressed(kb and kb.rKey) or pressed(pad and pad.leftStickButton) then
                open_board(source)
                return
            end
        end
    end
    original(menu)
end)

game.on("scene", remove_entry)
game.on("gameLoaded", remove_entry)
game.on("stop", remove_entry)
