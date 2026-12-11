local music = KaamoMusic
local ui = "UnityEngine.UIElements."
local station_menu = "GoF2Remake.UI.StationMenu"
local lounge_panel = "GoF2Remake.UI.LoungePanel"
local club = game.type("GoF2Remake.Data.KaamoClub")
local settings = game.type("GoF2Remake.Data.Settings")
local element = game.type(ui .. "VisualElement")
local label = game.type(ui .. "Label")
local button = game.type(ui .. "Button")
local scroll = game.type(ui .. "ScrollView")
local active

local function show(node, visible)
    game.style(node, { display = visible and "Flex" or "None" })
end

local function close(state)
    if not state.picker then return end
    for _, handle in ipairs(state.picker.handles) do game.off(handle) end
    state.picker.overlay:RemoveFromHierarchy()
    state.picker = nil
end

local function remove()
    if not active then return end
    close(active)
    game.off(active.click)
    active.button:RemoveFromHierarchy()
    active = nil
end

local function add(parent, node, style)
    if style then game.style(node, style) end
    parent:Add(node)
    return node
end

local function action(state, parent, text, callback, style)
    local node = button.__new()
    node.text = text
    node:AddToClassList("gof-semibold")
    add(parent, node, style)
    local handle = game.listen(node, "clicked", function()
        if active ~= state then return end
        state.menu:PlayRelease()
        callback()
    end)
    return node, handle
end

local function open(state)
    if state.picker or not state.visible then return end
    local tracks = music.tracks()
    if #tracks == 0 then return end
    local overlay = add(state.root, element.__new(), {
        position = "Absolute", left = 0, right = 0, top = 0, bottom = 0,
        alignItems = "Center", justifyContent = "Center", backgroundColor = "#040b148d",
    })
    overlay.name = "kaamo-music-overlay"
    local panel = add(overlay, element.__new(), {
        width = "75%", maxWidth = 720, maxHeight = "80%", minHeight = 0,
        backgroundColor = "#081624", paddingTop = 14, paddingBottom = 14,
        paddingLeft = 22, paddingRight = 22, borderTopWidth = 3, borderTopColor = "#e7a851",
    })
    local heading = add(panel, label.__new(music.text("点唱机", "Jukebox")), {
        fontSize = 29, color = "#fafbff", marginBottom = 8,
    })
    heading:AddToClassList("gof-semibold")
    local status = add(panel, label.__new(music.status()), {
        fontSize = 17, color = "#83d8f1", whiteSpace = "Normal", marginBottom = 10,
    })
    local list = add(panel, scroll.__new(), { flexShrink = 1, minHeight = 0 })
    local picker = { overlay = overlay, handles = {}, buttons = {}, status = status }
    state.picker = picker
    for _, track in ipairs(tracks) do
        local node, handle = action(state, list, track.label, function()
            music.select(track.id)
            status.text = music.status()
        end, {
            minHeight = 42, marginBottom = 3, paddingLeft = 12,
            unityTextAlign = "MiddleLeft", whiteSpace = "Normal", fontSize = 20,
        })
        picker.buttons[#picker.buttons + 1] = node
        picker.handles[#picker.handles + 1] = handle
    end
    local done, handle = action(state, panel, music.text("返回", "Back"), function()
        close(state)
        state.button:Focus()
    end, { minHeight = 42, marginTop = 10, fontSize = 20 })
    picker.buttons[#picker.buttons + 1] = done
    picker.handles[#picker.handles + 1] = handle
    picker.buttons[1]:Focus()
end

local function update(menu)
    local level = menu.level
    if not level or not level.Station or level.Station.index ~= club.Station or game.multiplayer() ~= "none" then
        if active and active.menu == menu then remove() end
        return
    end

    local root = game.field(menu, "root")
    local lounge = game.field(menu, "lounge")
    if active and (active.root ~= root or active.menu ~= menu or active.lounge ~= lounge) then remove() end
    if not root or not lounge then return end
    local story = game.field(menu, "storyDialogue")
    local visible = lounge.Active and not lounge.ChatOpen and not level.PlayerDeparting
        and not menu.IsDialogOpen and not game.field(menu, "SystemMenuOpen")
        and not (story and story.IsOpen)
        and not root:ClassListContains("missions-open") and not root:ClassListContains("status-open")
        and not root:ClassListContains("crew-open") and not root:ClassListContains("facility-open")
        and not root:ClassListContains("station-map-open")

    if not active then
        if not visible then return end
        local safe = game.field(menu, "safeArea")
        if not safe then return end
        local state = { menu = menu, root = root, lounge = lounge }
        state.button, state.click = action(state, safe, "", function() open(state) end)
        state.button.name = "kaamo-music-open"
        state.button:AddToClassList("lounge-back")
        active = state
    end

    local original_layout = settings.OriginalUi == true
    if original_layout ~= active.original_layout then
        active.original_layout = original_layout
        game.style(active.button, { left = original_layout and 174 or 258, bottom = original_layout and 3 or 40 })
    end
    if visible ~= active.visible then
        active.visible = visible
        if not visible then close(active) end
        show(active.button, visible)
    end
    local text = music.text("点唱机", "Jukebox")
    if active.button.text ~= text then active.button.text = text end
    if active.picker then
        local status = music.status()
        if active.picker.status.text ~= status then active.picker.status.text = status end
    end
end

game.patch(station_menu, "Update", function(original, menu)
    original(menu)
    update(menu)
end)

game.patch(station_menu, "Back", function(original, menu)
    if active and active.menu == menu and active.picker then
        close(active)
        active.button:Focus()
        menu:PlayRelease()
        return
    end
    original(menu)
end)

game.patch(lounge_panel, "NavItems", function(original, lounge)
    if active and active.lounge == lounge and active.visible and not lounge.ChatOpen then
        if active.picker then return active.picker.buttons end
        local items = original(lounge)
        items[#items + 1] = active.button
        return items
    end
    return original(lounge)
end)

game.patch(station_menu, "OnDestroy", function(original, menu)
    if active and active.menu == menu then remove() end
    original(menu)
end)

game.on("stop", remove)
