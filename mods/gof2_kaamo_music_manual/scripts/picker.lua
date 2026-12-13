local music = KaamoMusic
local ui = "UnityEngine.UIElements."
local station_menu = "GoF2Remake.UI.StationMenu"
local lounge_panel = "GoF2Remake.UI.LoungePanel"
local settings = game.type("GoF2Remake.Data.Settings")
local element = game.type(ui .. "VisualElement")
local label = game.type(ui .. "Label")
local button = game.type(ui .. "Button")
local scroll = game.type(ui .. "ScrollView")
local scroll_mode = game.type(ui .. "ScrollViewMode")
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
        width = "88%", maxWidth = 920, height = "80%", maxHeight = 760, minHeight = 0,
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
    local search = add(tools, field.__new(), { flexGrow = 1, minWidth = 220, height = 38, fontSize = 18 })
    search.name = "kaamo-music-search"
    search.label = music.text("搜索", "Search")
    search.tooltip = music.text("按歌名、文件夹或曲目分组搜索", "Search by title, folder, or group")
    local page = 1
    local page_size = 50
    local render
    local function tool_button(parent, caption, callback)
        local node = add_control(parent, caption, callback, {
            height = 38, paddingTop = 0, paddingBottom = 0, paddingLeft = 12, paddingRight = 12,
            marginLeft = 6, marginTop = 0, marginBottom = 0, fontSize = 16, unityTextAlign = "MiddleCenter",
        })
        node:AddToClassList("station-button")
        return node
    end
    local sequential_button
    local repeat_one_button
    local random_button
    local mode_buttons = {
        { mode = "sequential", name = "sequential", tooltip_zh = "顺序播放当前分类", tooltip_en = "Play this category in order" },
        { mode = "repeat_one", name = "repeat-one", tooltip_zh = "单曲循环当前曲目", tooltip_en = "Repeat the current track" },
        { mode = "random", name = "random", tooltip_zh = "随机播放当前分类", tooltip_en = "Shuffle this category" },
    }
    local mode_nodes = {}
    local mode_textures = {}
    for _, descriptor in ipairs(mode_buttons) do
        local ok, texture = pcall(game.texture, "icons/" .. descriptor.name:gsub("%-", "_") .. ".png")
        if ok then mode_textures[descriptor.mode] = texture end
    end
    local function update_mode_buttons()
        local mode = playback.mode()
        for _, descriptor in ipairs(mode_buttons) do
            local node = mode_nodes[descriptor.mode]
            local selected = mode == descriptor.mode
            local mode_focused = options.flight and picker.buttons[focused] == node
            node:EnableInClassList("lounge-row--selected", selected)
            game.style(node, {
                backgroundColor = (selected or mode_focused) and "#20475e" or "#102536",
                color = (selected or mode_focused) and "#ffffff" or "#c7d7e2",
            })
        end
    end
    for _, descriptor in ipairs(mode_buttons) do
        local mode = descriptor.mode
        local node = tool_button(tools, "", function()
            playback.set_mode(mode)
            update_mode_buttons()
        end)
        mode_nodes[mode] = node
        node.name = "kaamo-music-mode-" .. descriptor.name
        node.tooltip = music.text(descriptor.tooltip_zh, descriptor.tooltip_en)
        node.text = ""
        game.style(node, {
            width = 40, minWidth = 40, maxWidth = 40, height = 38,
            paddingLeft = 0, paddingRight = 0,
            backgroundImage = mode_textures[mode],
        })
        if mode == "sequential" then sequential_button = node
        elseif mode == "repeat_one" then repeat_one_button = node
        else random_button = node end
    end
    update_mode_buttons()
    add(panel, label.__new(music.text(
        "自定义歌曲：退出游戏后，将 OGG、WAV 或 MP3 放入模组 tracks 文件夹，再重启游戏。FLAC 请先转换。",
        "Custom songs: copy OGG, WAV, or MP3 files into the mod's tracks folder while the game is closed, then restart. Convert FLAC first.")), {
        fontSize = 14, color = "#83a7bc", whiteSpace = "Normal", flexShrink = 0,
        marginLeft = 20, marginRight = 20, marginBottom = 6,
    })
    local category_scroll = scroll.__new(scroll_mode.Horizontal)
    category_scroll.name = "kaamo-music-categories"
    category_scroll.verticalScrollerVisibility = scroller.Hidden
    category_scroll.horizontalScrollerVisibility = scroller.Hidden
    add(panel, category_scroll, {
        height = 44, minHeight = 44, flexShrink = 0, marginLeft = 15, marginRight = 15,
        marginBottom = 6, backgroundColor = "#081420",
    })
    local category_row = add(category_scroll, element.__new(), {
        flexDirection = "Row", alignItems = "Center", flexShrink = 0, height = 44,
    })
    pcall(function()
        local drag_scroll = game.type("GoF2Remake.UI.DragScroll")
        category_scroll:AddManipulator(drag_scroll.__new(category_scroll))
    end)
    local category_tabs = {}
    local category_tab_ids = {}
    local category_button_indices = {}
    local selected_category = "all"
    local categories = {
        { id = "all", label = music.text("全部", "All") },
        { id = "Custom Music", label = music.text("自定义音乐", "Custom Music") },
    }
    local seen_categories = { ["Custom Music"] = true }
    for _, track in ipairs(tracks) do
        if track.category and not seen_categories[track.category] then
            seen_categories[track.category] = true
            categories[#categories + 1] = { id = track.category, label = track.category_label }
        end
    end
    local function update_category_tabs()
        for id, tab in pairs(category_tabs) do
            local selected = id == selected_category
            local focused_tab = options.flight and picker.buttons[focused] == tab
            tab:EnableInClassList("lounge-row--selected", selected)
            game.style(tab, {
                backgroundColor = (selected or focused_tab) and "#20475e" or "#102536",
                color = (selected or focused_tab) and "#ffffff" or "#c7d7e2",
            })
            if options.flight then
                game.style(tab, { borderLeftColor = selected and "#f0aa52" or focused_tab and "#8bcce6" or "#1f4055" })
            end
        end
    end
    for _, category in ipairs(categories) do
        local tab = add_control(category_row, category.label, function()
            if selected_category == category.id then return end
            selected_category = category.id
            page = 1
            update_category_tabs()
            if render then render(false) end
            pcall(function() category_scroll:ScrollTo(category_tabs[selected_category]) end)
        end, {
            minWidth = math.max(104, #category.label:gsub("[\128-\191]", "") * 15 + 30), height = 36, flexShrink = 0,
            paddingTop = 0, paddingBottom = 0, paddingLeft = 12, paddingRight = 12,
            marginLeft = 3, marginRight = 3, fontSize = 16, unityTextAlign = "MiddleCenter",
        })
        tab:AddToClassList("station-button")
        category_tabs[category.id] = tab
        category_tab_ids[tab] = category.id
        category_button_indices[tab] = #picker.buttons
    end
    local function fit_categories()
        local last = category_row.childCount > 0 and category_row:ElementAt(category_row.childCount - 1)
        if not last or last.layout.xMax <= 0 then return end
        local width = last.layout.xMax + 4
        game.style(category_row, { minWidth = width })
        game.style(category_scroll.contentContainer, { minWidth = width })
        pcall(function() category_scroll:ScrollTo(category_tabs[selected_category]) end)
    end
    local row_geometry_ok, row_geometry = pcall(game.uiEvent, category_row, "GeometryChangedEvent", fit_categories)
    if row_geometry_ok and row_geometry then picker.handles[#picker.handles + 1] = row_geometry end
    local scroll_geometry_ok, scroll_geometry = pcall(game.uiEvent, category_scroll, "GeometryChangedEvent", fit_categories)
    if scroll_geometry_ok and scroll_geometry then picker.handles[#picker.handles + 1] = scroll_geometry end
    local list = scroll.__new()
    list.name = "kaamo-music-track-list"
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
    update_category_tabs()

    local function sync_focus(index)
        local previous = picker.buttons[focused]
        if options.flight then
            if previous and previous ~= sequential_button and previous ~= repeat_one_button
                and previous ~= random_button and not category_tab_ids[previous] then
                game.style(previous, { backgroundColor = "#102536" })
            end
        end
        focused = index
        update_mode_buttons()
        update_category_tabs()
        if options.flight then
            local current = picker.buttons[index]
            if current and current ~= sequential_button and current ~= repeat_one_button
                and current ~= random_button and not category_tab_ids[current] then
                game.style(current, { backgroundColor = "#20475e" })
            end
        end
    end
    render = function(focus_list)
        local restore_row_focus = focused > fixed_buttons and not picker.typing()
        local words = {}
        for word in (search.value or ""):lower():gmatch("%S+") do words[#words + 1] = word end
        local matches = {}
        for _, track in ipairs(tracks) do
            local haystack = (track.label .. " " .. (track.group or "") .. " " .. track.id):lower()
            local match = true
            if selected_category ~= "all" and track.category ~= selected_category then match = false end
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
    local revision = music.track_revision()
    picker.handles[#picker.handles + 1] = game.uiEvent(overlay, "FocusInEvent", function(event)
        local target = event.target
        for index, node in ipairs(picker.buttons) do
            if target == node then
                sync_focus(index)
                if category_tab_ids[node] then
                    category_scroll:ScrollTo(node)
                elseif index > fixed_buttons then
                    list:ScrollTo(node)
                end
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
        local current_revision = music.track_revision()
        local current_query = search.value or ""
        if query ~= current_query or current_revision ~= revision then
            if current_revision ~= revision then tracks = playback.tracks() end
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
                if category_tab_ids[node] then
                    category_scroll:ScrollTo(node)
                elseif index > fixed_buttons then
                    list:ScrollTo(node)
                end
                break
            end
        end
    end
    picker.categoryStep = function(delta)
        if not live or delta == 0 then return end
        local current = picker.buttons[focused]
        local current_id = category_tab_ids[current] or selected_category
        local current_index = 1
        for index, category in ipairs(categories) do
            if category.id == current_id then current_index = index; break end
        end
        local next_index = current_index + (delta > 0 and 1 or -1)
        local category = categories[next_index]
        local target = category and category_tabs[category.id]
        local index = target and category_button_indices[target]
        if index then
            sync_focus(index)
            target:Focus()
            category_scroll:ScrollTo(target)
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
    if not level or not level.Station or not level.musicSource or game.multiplayer() ~= "none" then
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
