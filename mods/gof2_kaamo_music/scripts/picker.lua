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
local field = game.type(ui .. "TextField")
local scroller = game.type(ui .. "ScrollerVisibility")
local picking = game.type(ui .. "PickingMode")
local active

local function show(node, visible)
    game.style(node, { display = visible and "Flex" or "None" })
end

local function detach(node)
    pcall(function()
        if not node.resourcesReleased and node.parent and not node.parent.resourcesReleased then
            node:RemoveFromHierarchy()
        end
    end)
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
    local importing = KaamoMusicImport and KaamoMusicImport.status()
    if importing and importing ~= "" then status = status .. "\n" .. importing end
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
    local row_handles = {}
    local focused = 1
    local function close_picker()
        if not live then return end
        live = false
        for _, handle in ipairs(picker.handles) do pcall(game.off, handle) end
        for _, handle in ipairs(row_handles) do pcall(game.off, handle) end
        detach(overlay)
        if options.on_close then options.on_close() end
    end
    local function add_control(parent, caption, callback, style, handles)
        local invoke = function()
            if not live then return end
            if options.sound then options.sound() end
            callback()
        end
        local node, handle = action(parent, caption, invoke, style)
        picker.buttons[#picker.buttons + 1] = node
        picker.controls[node] = invoke
        handles = handles or picker.handles
        handles[#handles + 1] = handle
        if options.flight then
            game.style(node, { backgroundColor = "#102536", color = "#ddecf5", backgroundImage = "None",
                borderTopWidth = 0, borderRightWidth = 0, borderBottomWidth = 0,
                borderLeftWidth = 3, borderLeftColor = "#1f4055" })
        end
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
    local tools = add(panel, element.__new(), {
        flexDirection = "Row", flexWrap = "Wrap", alignItems = "Center", flexShrink = 0,
        paddingLeft = 15, paddingRight = 15, paddingBottom = 8,
    })
    local search = add(tools, field.__new(), { flexGrow = 1, minWidth = 180, height = 36, fontSize = 18 })
    search.name = "kaamo-music-search"
    search.label = music.text("搜索", "Search")
    search.tooltip = music.text("按歌名、文件夹或曲目分组搜索", "Search by title, folder, or group")
    local page = 1
    local page_size = 50
    local render
    local function tool_button(parent, caption, callback)
        local node = add_control(parent, caption, callback, {
            height = 36, paddingTop = 0, paddingBottom = 0, paddingLeft = 10, paddingRight = 10,
            marginLeft = 4, marginTop = 0, marginBottom = 0, fontSize = 16, unityTextAlign = "MiddleCenter",
        })
        node:AddToClassList("station-button")
        return node
    end
    if KaamoMusicImport then
        tool_button(tools, music.text("添加歌曲", "Add songs"), function() KaamoMusicImport.start("files") end)
        tool_button(tools, music.text("登记曲库", "Register library"), function() KaamoMusicImport.register() end)
        tool_button(tools, music.text("刷新曲库", "Refresh libraries"), function() KaamoMusicImport.refresh() end)
    end
    local library_row = add(panel, element.__new(), {
        flexDirection = "Row", flexWrap = "Wrap", alignItems = "Center", flexShrink = 0,
        paddingLeft = 15, paddingRight = 15, paddingBottom = 8,
    })
    local libraries = KaamoMusicImport and KaamoMusicImport.libraries() or {}
    local selected_library
    local function library_label()
        if not selected_library then return music.text("全部曲库", "All libraries") end
        for _, library in ipairs(libraries) do
            if library.id == selected_library then
                return library.name .. (library.available and "" or music.text("（不可用）", " (unavailable)"))
            end
        end
        return music.text("全部曲库", "All libraries")
    end
    local function choose_library()
        if #libraries == 0 then return end
        local at = 0
        for index, library in ipairs(libraries) do
            if library.id == selected_library then at = index end
        end
        selected_library = at == #libraries and nil or libraries[at + 1].id
        page = 1
        if render then render(false) end
    end
    local filter_button = tool_button(library_row, library_label(), choose_library)
    filter_button.name = "kaamo-music-library-filter"
    local remove_library_button
    if KaamoMusicImport then
        remove_library_button = tool_button(library_row, music.text("移除所选曲库登记", "Remove selected library"), function()
            if selected_library then KaamoMusicImport.remove(selected_library) end
        end)
        remove_library_button.name = "kaamo-music-remove-library"
        remove_library_button:SetEnabled(false)
    end
    local list = scroll.__new()
    list.name = "kaamo-music-track-list"
    list:AddToClassList("gof-no-scroll-bar")
    list.verticalScrollerVisibility = scroller.Auto
    list.horizontalScrollerVisibility = scroller.Hidden
    add(panel, list, {
        flexGrow = 1, flexShrink = 1, minHeight = 0, paddingLeft = 16, paddingRight = 10,
        paddingTop = 5, paddingBottom = 10, backgroundColor = "#081420", borderTopWidth = 1, borderTopColor = "#315469",
    })
    local footer = add(panel, element.__new(), {
        flexDirection = "Row", alignItems = "Center", justifyContent = "SpaceBetween", flexShrink = 0,
        paddingLeft = 15, paddingRight = 15, paddingTop = 4, paddingBottom = 4,
    })
    local previous_page = tool_button(footer, music.text("上一页", "Previous"), function() page = page - 1; render(true) end)
    local page_label = add(footer, label.__new(""), { fontSize = 16, color = "#83a7bc" })
    local next_page = tool_button(footer, music.text("下一页", "Next"), function() page = page + 1; render(true) end)
    local fixed_buttons = #picker.buttons

    local function sync_focus(index)
        if options.flight then
            if picker.buttons[focused] then game.style(picker.buttons[focused], { backgroundColor = "#102536" }) end
            game.style(picker.buttons[index], { backgroundColor = "#20475e" })
        end
        focused = index
    end
    render = function(focus_list)
        local restore_row_focus = focused > fixed_buttons and not picker.typing()
        local words = {}
        for word in (search.value or ""):lower():gmatch("%S+") do words[#words + 1] = word end
        local matches = {}
        for _, track in ipairs(tracks) do
            local haystack = (track.label .. " " .. (track.group or "") .. " " .. track.id):lower()
            local match = true
            if selected_library and track.id ~= "default" and track.library ~= selected_library then match = false end
            for _, word in ipairs(words) do
                if not haystack:find(word, 1, true) then match = false; break end
            end
            if match then matches[#matches + 1] = track end
        end
        local pages = math.max(1, math.ceil(#matches / page_size))
        page = math.max(1, math.min(page, pages))
        show(footer, pages > 1)
        previous_page:SetEnabled(page > 1)
        next_page:SetEnabled(page < pages)
        page_label.text = page .. " / " .. pages
        filter_button.text = library_label()
        if remove_library_button then remove_library_button:SetEnabled(selected_library ~= nil) end

        for _, handle in ipairs(row_handles) do pcall(game.off, handle) end
        row_handles = {}
        for i = #picker.buttons, fixed_buttons + 1, -1 do
            picker.controls[picker.buttons[i]] = nil
            picker.buttons[i] = nil
        end
        picker.rows, picker.playing = {}, nil
        list:Clear()
        list.scrollOffset = Vector2.zero
        local group
        for index = (page - 1) * page_size + 1, math.min(page * page_size, #matches) do
            local track = matches[index]
            if track.group ~= group then
                group = track.group
                if group then
                    local section = add(list, label.__new(group), {
                        fontSize = 16, color = "#83a7bc", paddingLeft = 12, marginTop = 10, marginBottom = 3, flexShrink = 0,
                    })
                    section.pickingMode = picking.Ignore
                    section:AddToClassList("gof-semibold")
                end
            end
            local id = track.id
            local node = add_control(list, track.label, function()
                playback.select(id)
                refresh_playback(picker, playback)
            end, {
                minHeight = 42, flexShrink = 0, marginLeft = 0, marginRight = 5, marginTop = 0,
                marginBottom = 3, paddingLeft = 12, unityTextAlign = "MiddleLeft", whiteSpace = "Normal", fontSize = 19,
            }, row_handles)
            node:AddToClassList("lounge-row")
            picker.rows[id] = node
        end
        if #matches == 0 then
            add(list, label.__new(music.text("没有匹配的曲目", "No matching tracks")),
                { fontSize = 18, color = "#83a7bc", marginTop = 12 })
        end
        refresh_playback(picker, playback)
        if focus_list or restore_row_focus then
            local first_row = picker.buttons[fixed_buttons + 1]
            sync_focus(first_row and fixed_buttons + 1 or 1)
            local target = first_row or done
            target:Focus()
        elseif focused > #picker.buttons then
            focused = 1
        end
    end
    local query = search.value or ""
    local revision = music.library_revision()
    picker.handles[#picker.handles + 1] = game.uiEvent(overlay, "FocusInEvent", function(event)
        local target = event.target
        for index, node in ipairs(picker.buttons) do
            if target == node then
                sync_focus(index)
                if index > fixed_buttons then list:ScrollTo(node) end
                break
            end
        end
    end)
    picker.close = close_picker
    picker.typing = function()
        local controller = root.focusController
        local target = controller and controller.focusedElement
        return target and (target == search or search:Contains(target))
    end
    picker.refresh = function()
        if not live then return end
        local current_revision = music.library_revision()
        local current_query = search.value or ""
        if query ~= current_query or current_revision ~= revision then
            if current_revision ~= revision then tracks = playback.tracks() end
            libraries = KaamoMusicImport and KaamoMusicImport.libraries() or {}
            if selected_library then
                local available = false
                for _, library in ipairs(libraries) do if library.id == selected_library then available = true end end
                if not available then selected_library = nil end
            end
            page, query, revision = 1, current_query, current_revision
            render(false)
        end
        refresh_playback(picker, playback)
    end
    picker.step = function(delta)
        if not live then return end
        for index = focused + delta, delta > 0 and #picker.buttons or 1, delta do
            local node = picker.buttons[index]
            if node.enabledInHierarchy then
                sync_focus(index)
                node:Focus()
                if index > fixed_buttons then list:ScrollTo(node) end
                break
            end
        end
    end
    picker.activate = function() if live then picker.controls[picker.buttons[focused]]() end end
    render(true)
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
