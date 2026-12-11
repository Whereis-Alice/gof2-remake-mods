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
local picking = game.type(ui .. "PickingMode")
local active

local function show(node, visible)
    game.style(node, { display = visible and "Flex" or "None" })
end

local function detach(node)
    if not node.resourcesReleased and node.parent and not node.parent.resourcesReleased then
        node:RemoveFromHierarchy()
    end
end

local function close(state)
    local picker = state.picker
    if not picker then return end
    state.picker = nil
    picker.close()
end

local function remove()
    local state = active
    if not state then return end
    active = nil
    close(state)
    pcall(game.off, state.click)
    detach(state.button)
end

local function child_named(parent, name)
    for i = 0, parent.childCount - 1 do
        local child = parent:ElementAt(i)
        if child.name == name then return child end
    end
end

local function recruitment_open(root)
    return child_named(root, "crew-services-recruitment") ~= nil
end

local function position_launcher(state)
    local classic = settings.OriginalUi == true
    local up = classic and 3 or 40
    local left = classic and 181 or 258
    local back = child_named(state.safe, "loungeBack")
    local recruit = child_named(state.safe, "crew-services-recruitment-button")
    local preceding = recruit or back
    if recruit then left = classic and 437 or 478 end
    if preceding then
        local edge = preceding.layout.xMax
        if edge > 0 then left = math.max(left, edge + 18) end
    end
    local width = state.safe.layout.width
    if width > 0 and left + (classic and 159 or 200) + 16 > width then
        left = classic and 5 or 40
        up = classic and 43 or 115
    end
    if state.left == left and state.bottom == up then return end
    state.left, state.bottom = left, up
    game.style(state.button, { left = left, bottom = up })
end

local function add(parent, node, style)
    if style then game.style(node, style) end
    parent:Add(node)
    return node
end

local function action(parent, text, callback, style)
    local node = button.__new()
    node.text = text
    node:AddToClassList("gof-semibold")
    add(parent, node, style)
    local handle = game.listen(node, "clicked", callback)
    return node, handle
end

local function refresh_playback(picker, playback)
    local status = playback.status()
    if picker.status.text ~= status then picker.status.text = status end
    local id = playback.playing()
    if picker.playing == id then return end
    local previous = picker.rows[picker.playing]
    local current = picker.rows[id]
    if previous then previous:EnableInClassList("lounge-row--selected", false) end
    if current then current:EnableInClassList("lounge-row--selected", true) end
    if picker.flight then
        if previous then game.style(previous, { borderLeftColor = "#1f4055" }) end
        if current then game.style(current, { borderLeftColor = "#f0aa52" }) end
    end
    picker.playing = id
end

local function open_picker(root, playback, options)
    local tracks = playback.tracks()
    if #tracks == 0 then return end
    local overlay = add(root, element.__new(), {
        position = "Absolute", left = 0, right = 0, top = 0, bottom = 0,
        alignItems = "Center", justifyContent = "Center", backgroundColor = "#040b14b8",
    })
    overlay.name = "kaamo-music-overlay"
    local live = true
    local picker = { element = overlay, handles = {}, buttons = {}, rows = {}, controls = {}, flight = options.flight }
    local function close_picker()
        if not live then return end
        live = false
        for _, handle in ipairs(picker.handles) do pcall(game.off, handle) end
        detach(overlay)
        if options.on_close then options.on_close() end
    end
    local function add_control(parent, caption, callback, style)
        local invoke = function()
            if not live then return end
            if options.sound then options.sound() end
            callback()
        end
        local node, handle = action(parent, caption, invoke, style)
        picker.buttons[#picker.buttons + 1] = node
        picker.controls[node] = invoke
        picker.handles[#picker.handles + 1] = handle
        return node
    end
    local panel = add(overlay, element.__new(), {
        width = "88%", maxWidth = 720, height = "76%", maxHeight = 680, minHeight = 0,
        backgroundColor = "#0b1927", borderTopWidth = 3, borderTopColor = "#ecab53",
        borderBottomWidth = 1, borderBottomColor = "#315469", borderLeftWidth = 1,
        borderLeftColor = "#315469", borderRightWidth = 1, borderRightColor = "#315469",
    })
    local header = add(panel, element.__new(), {
        flexDirection = "Row", alignItems = "Center", justifyContent = "SpaceBetween",
        paddingLeft = 20, paddingRight = 16, paddingTop = 10, paddingBottom = 8, flexShrink = 0,
    })
    local heading = add(header, label.__new(options.title or music.text("点唱机", "Jukebox")), {
        fontSize = 28, color = "#f3f9ff",
    })
    heading:AddToClassList("gof-semibold")
    local done = add_control(header, music.text("关闭", "Close"), close_picker,
        { marginTop = 0, marginBottom = 0, minWidth = 88, height = 36, paddingTop = 0,
        paddingBottom = 0, fontSize = 17, unityTextAlign = "MiddleCenter" })
    done:AddToClassList("station-button")
    picker.status = add(panel, label.__new(playback.status()), {
        fontSize = 17, color = "#87daf1", whiteSpace = "Normal", flexShrink = 0,
        marginLeft = 20, marginRight = 20, marginBottom = 10,
    })
    local list = add(panel, scroll.__new(), {
        flexGrow = 1, flexShrink = 1, minHeight = 0, paddingLeft = 16, paddingRight = 10,
        paddingTop = 5, paddingBottom = 10, backgroundColor = "#081420", borderTopWidth = 1, borderTopColor = "#315469",
    })
    list.name = "kaamo-music-track-list"
    local group
    for _, track in ipairs(tracks) do
        if track.group ~= group then
            group = track.group
            if group then
                local heading = add(list, label.__new(group), {
                    fontSize = 16, color = "#83a7bc", paddingLeft = 12, marginTop = 10, marginBottom = 3, flexShrink = 0,
                })
                heading.pickingMode = picking.Ignore
                heading:AddToClassList("gof-semibold")
            end
        end
        local id = track.id
        local node = add_control(list, track.label, function()
            playback.select(id)
            refresh_playback(picker, playback)
        end, {
            minHeight = 42, flexShrink = 0, marginLeft = 0, marginRight = 5, marginTop = 0,
            marginBottom = 3, paddingLeft = 12, unityTextAlign = "MiddleLeft", whiteSpace = "Normal", fontSize = 19,
        })
        node:AddToClassList("lounge-row")
        picker.rows[id] = node
    end
    local focused = 2
    if options.flight then
        for _, node in ipairs(picker.buttons) do
            game.style(node, { backgroundColor = "#102536", color = "#ddecf5", backgroundImage = "None",
                borderTopWidth = 0, borderRightWidth = 0, borderBottomWidth = 0,
                borderLeftWidth = 3, borderLeftColor = "#1f4055" })
        end
    end
    local function sync_focus(index)
        if options.flight then
            game.style(picker.buttons[focused], { backgroundColor = "#102536" })
            game.style(picker.buttons[index], { backgroundColor = "#20475e" })
        end
        focused = index
    end
    picker.handles[#picker.handles + 1] = game.uiEvent(overlay, "FocusInEvent", function(event)
        local target = event.target
        for index, node in ipairs(picker.buttons) do
            if target == node then
                sync_focus(index)
                if node ~= done then list:ScrollTo(node) end
                break
            end
        end
    end)
    picker.close = close_picker
    picker.refresh = function() if live then refresh_playback(picker, playback) end end
    picker.step = function(delta)
        if not live then return end
        local next_index = math.max(1, math.min(#picker.buttons, focused + delta))
        local node = picker.buttons[next_index]
        sync_focus(next_index)
        node:Focus()
        if node ~= done then list:ScrollTo(node) end
    end
    picker.activate = function() if live then picker.controls[picker.buttons[focused]]() end end
    picker.refresh()
    sync_focus(2)
    picker.buttons[2]:Focus()
    return picker
end

KaamoMusicPicker = { open = open_picker }

local function open(state)
    if state.picker or not state.visible or recruitment_open(state.root) then return end
    state.picker = open_picker(state.root, music, {
        sound = function() state.menu:PlayRelease() end,
        on_close = function()
            local focus = state.picker ~= nil
            state.picker = nil
            if focus and not state.button.resourcesReleased then state.button:Focus() end
        end,
    })
end

local function update(menu)
    local level = menu.level
    if not level or not level.Station or level.Station.index ~= club.Station or game.multiplayer() ~= "none" then
        if active and active.menu == menu then remove() end
        return
    end

    local root = game.field(menu, "root")
    local lounge = game.field(menu, "lounge")
    if active and (active.root ~= root or active.menu ~= menu or active.lounge ~= lounge or active.button.resourcesReleased) then remove() end
    if not root or root.resourcesReleased or not lounge then return end
    local story = game.field(menu, "storyDialogue")
    local visible = lounge.Active and not lounge.ChatOpen and not level.PlayerDeparting
        and not menu.IsDialogOpen and not game.field(menu, "SystemMenuOpen")
        and not (story and story.IsOpen)
        and not root:ClassListContains("missions-open") and not root:ClassListContains("status-open")
        and not root:ClassListContains("crew-open") and not root:ClassListContains("facility-open")
        and not root:ClassListContains("station-map-open") and not recruitment_open(root)

    if not active then
        if not visible then return end
        local safe = game.field(menu, "safeArea")
        if not safe or safe.resourcesReleased then return end
        local state = { menu = menu, root = root, lounge = lounge, safe = safe }
        state.button, state.click = action(safe, "", function()
            if active ~= state then return end
            state.menu:PlayRelease()
            open(state)
        end)
        state.button.name = "kaamo-music-open"
        state.button:AddToClassList("lounge-back")
        active = state
    end

    if visible ~= active.visible then
        active.visible = visible
        if not visible then close(active) end
        show(active.button, visible)
    end
    if not visible then return end
    position_launcher(active)
    local text = music.text("点唱机", "Jukebox")
    if active.button.text ~= text then active.button.text = text end
    if active.picker then active.picker.refresh() end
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

-- Recruitment can consume StationMenu.Update while its board is open.
game.on("lateUpdate", function()
    if active and active.visible and not active.root.resourcesReleased and not active.button.resourcesReleased
        and recruitment_open(active.root) then
        close(active)
        active.visible = false
        show(active.button, false)
    end
end)
game.on("scene", remove)
game.on("stop", remove)
