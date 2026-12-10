local cargo = RemoteTransport
local ui = "UnityEngine.UIElements."
local element_type = game.type(ui .. "VisualElement")
local label_type = game.type(ui .. "Label")
local button_type = game.type(ui .. "Button")
local field_type = game.type(ui .. "TextField")
local scroll_type = game.type(ui .. "ScrollView")
local picking = game.type(ui .. "PickingMode")
local time = game.type("UnityEngine.Time")
local item_info = "GoF2Remake.UI.ItemInfo"
local text = cargo.text

local colors = {
    panel = "#071421da", list = "#09182530", detail = "#0c1d2b9e", line = "#24485c",
    cyan = "#5ed8ff", amber = "#ffb353", ink = "#e4eff8", muted = "#a5bdcf",
    row = "#0d203080", inspected = "#16435acc", selected = "#13576b", field = "#142b3b",
    action = "#102a3c", confirm = "#63431f", clear = "#00000000"
}

local function group(parent, styles, class)
    local node = element_type.__new()
    if class then node:AddToClassList(class) end
    if styles then game.style(node, styles) end
    if parent then parent:Add(node) end
    return node
end

local function label(parent, value, styles, class)
    local node = label_type.__new(value)
    node.pickingMode = picking.Ignore
    if class then node:AddToClassList(class) end
    if styles then game.style(node, styles) end
    parent:Add(node)
    return node
end

local function set_border(node, color)
    game.style(node, { borderTopColor = color, borderRightColor = color,
        borderBottomColor = color, borderLeftColor = color })
end

local function style_button(node, primary)
    node:AddToClassList("gof-semibold")
    game.style(node, {
        minHeight = 42, marginLeft = 4, marginRight = 4, marginTop = 0, marginBottom = 0,
        paddingLeft = 14, paddingRight = 14,
        borderTopWidth = 1, borderBottomWidth = 1, borderLeftWidth = 1, borderRightWidth = 1,
        borderTopLeftRadius = 3, borderTopRightRadius = 3, borderBottomLeftRadius = 3, borderBottomRightRadius = 3,
        color = colors.ink, backgroundColor = primary and colors.confirm or colors.action, backgroundImage = "None",
        fontSize = 18, unityTextAlign = "MiddleCenter",
    })
    set_border(node, primary and colors.amber or colors.line)
end

local function tone(amount)
    return amount .. text(" 吨", " t")
end

local function selected_amounts(selected)
    local kinds, total = 0, 0
    for _, count in pairs(selected) do
        kinds = kinds + 1
        total = total + count
    end
    return kinds, total
end

local function category_name(kind)
    if kind == 0 then return text("主武器", "Primary") end
    if kind == 1 then return text("副武器", "Secondary") end
    if kind == 2 then return text("炮塔", "Turrets") end
    if kind == 3 then return text("装备", "Equipment") end
    if kind == 4 then return text("商品与材料", "Commodities") end
    return text("全部", "All")
end

local function cargo_kind(item)
    return item.type or (item.commodity and 4 or 3)
end

local function sorted_rows(rows)
    local ordered = {}
    for index, row in ipairs(rows) do ordered[index] = row end
    table.sort(ordered, function(a, b)
        local left, right = cargo_kind(a), cargo_kind(b)
        if left ~= right then return left < right end
        if a.category ~= b.category then return (a.category or "") < (b.category or "") end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return ordered
end

local function open(root, direction, on_close, on_complete)
    local snapshot, reason = cargo.snapshot(direction)
    if not snapshot then return nil, reason end
    local ordered = sorted_rows(snapshot.rows)
    local sending = direction == "send"
    local selected, icons = {}, {}
    local filter_kind, query, only_selected = -1, "", false
    local search_field, amount_input, detail_summary, inspected
    local native_info, cached_details = nil, {}
    local state = "select"
    local active = true
    local last_activation_frame
    local render, render_rows, render_details

    local overlay = group(nil, {
        position = "absolute", top = 0, bottom = 0, left = 0, right = 0,
        alignItems = "center", justifyContent = "center", backgroundColor = "#040a127a",
    })
    overlay.name = "remote-transport-overlay"
    local window = group(overlay, {
        width = "94%", height = "88%", maxWidth = 1500, maxHeight = 1000,
        backgroundColor = colors.panel, borderTopWidth = 3, borderTopColor = colors.amber,
        borderBottomWidth = 1, borderBottomColor = colors.line, borderLeftWidth = 1,
        borderLeftColor = colors.line, borderRightWidth = 1, borderRightColor = colors.line,
    })
    local head = group(window, {
        flexDirection = "row", justifyContent = "SpaceBetween", alignItems = "center",
        paddingTop = 8, paddingBottom = 8, paddingLeft = 20, paddingRight = 14,
        borderBottomWidth = 1, borderBottomColor = colors.line,
    })
    label(head, text("远程运输服务", "Remote Transport Service"), { fontSize = 28, color = "#ffffff" }, "gof-semibold")
    label(head, sending and text("寄存 · 货舱 → 卡莫仓库", "Send · Hold → Kaamo Storage")
        or text("取回 · 卡莫仓库 → 货舱", "Retrieve · Kaamo Storage → Hold"),
        { fontSize = 17, color = colors.muted, marginLeft = 12 })
    local tools = group(window, { paddingLeft = 16, paddingRight = 16 })
    local body = group(window, { flexDirection = "row", flexGrow = 1, flexShrink = 1, minHeight = 0,
        borderTopWidth = 1, borderTopColor = colors.line })
    local list = scroll_type.__new()
    list.name = "remote-transport-list"
    game.style(list, { flexGrow = 1, flexShrink = 1, minWidth = 0, minHeight = 0,
        backgroundColor = colors.list, paddingLeft = 8, paddingRight = 8 })
    body:Add(list)
    local details = group(body, { width = "43%", minWidth = 0, minHeight = 0, flexShrink = 1,
        backgroundColor = colors.detail, borderLeftWidth = 1, borderLeftColor = colors.line })
    details.name = "remote-transport-details"
    local detail_scroll = scroll_type.__new()
    detail_scroll.name = "remote-transport-details-scroll"
    game.style(detail_scroll, { flexGrow = 1, flexShrink = 1, minHeight = 0,
        paddingLeft = 18, paddingRight = 18, paddingTop = 14, paddingBottom = 14 })
    details:Add(detail_scroll)
    local detail_actions = group(details, { flexDirection = "row", flexWrap = "wrap", alignItems = "center",
        paddingLeft = 12, paddingRight = 12, paddingTop = 9, paddingBottom = 9,
        borderTopWidth = 1, borderTopColor = colors.line })
    local bottom = group(window, {
        paddingLeft = 16, paddingRight = 16, paddingTop = 8, paddingBottom = 10,
        borderTopWidth = 1, borderTopColor = colors.line,
    })
    local notice = label(bottom, "", { color = colors.amber, fontSize = 18, whiteSpace = "normal" })
    local footer = group(bottom, { flexDirection = "row", flexWrap = "wrap", alignItems = "center", justifyContent = "SpaceBetween" })
    local meters = label(footer, "", { color = colors.ink, fontSize = 17, whiteSpace = "normal", flexShrink = 1 }, "gof-semibold")
    local actions = group(footer, { flexDirection = "row", flexWrap = "wrap", maxWidth = "100%" })

    local handle = { element = overlay }
    local events = {}
    local top_controls, row_controls, detail_controls, bottom_controls = {}, {}, {}, {}
    local rows_by_id = {}
    local highlighted

    local function invoke(control)
        local frame = time.frameCount
        if not active or last_activation_frame == frame then return false end
        last_activation_frame = frame
        control.invoke()
        return true
    end

    local function button(parent, title, callback, controls, primary)
        local control = { invoke = callback, primary = primary }
        local node = button_type.__new(function() invoke(control) end)
        node.text = title
        control.node = node
        controls[#controls + 1] = control
        style_button(node, primary)
        parent:Add(node)
        return node, control
    end

    local function field(parent, value, controls)
        local node = field_type.__new()
        node.value = value
        game.style(node, {
            flexGrow = 1, flexShrink = 1, minWidth = 120, height = 42, minHeight = 42,
            marginLeft = 6, marginRight = 5, marginTop = 0, marginBottom = 0,
            color = colors.ink, fontSize = 19, backgroundColor = colors.field,
            borderBottomColor = colors.cyan, borderBottomWidth = 1,
        })
        if node.childCount > 0 then
            local ok, input = pcall(game.call, node, "ElementAt", node.childCount - 1)
            if ok and input then pcall(game.style, input, {
                color = colors.ink, backgroundColor = colors.field,
                paddingLeft = 9, paddingRight = 9, marginTop = 1, marginBottom = 1,
            }) end
        end
        controls[#controls + 1] = { node = node }
        parent:Add(node)
        return node
    end

    local function all_controls()
        local controls = {}
        for _, section in ipairs({ top_controls, row_controls, detail_controls, bottom_controls }) do
            for _, control in ipairs(section) do controls[#controls + 1] = control end
        end
        return controls
    end

    local function focused_control(controls, target)
        if not target then
            local controller = game.field(overlay, "focusController")
            target = controller and game.field(controller, "focusedElement")
        end
        if target then
            for index, control in ipairs(controls) do
                if control.node == target or control.node:Contains(target) then return control, index end
            end
        end
    end

    local function focus_control(control)
        if list:Contains(control.node) then list:ScrollTo(control.node) end
        control.node:Focus()
    end

    local function highlight(control, focused)
        if not control or not control.invoke then return end
        if control.row then
            game.style(control.node, { borderLeftColor = focused and colors.amber or control.inspected and colors.cyan or colors.row })
        elseif control.active_tab then
            game.style(control.node, { borderBottomColor = control.active_tab() and colors.amber or focused and colors.cyan or colors.clear })
        else
            set_border(control.node, (focused or control.primary) and colors.amber or colors.line)
        end
    end

    function handle.isOpen() return active end

    function handle.typing()
        if not active then return false end
        local control = focused_control(all_controls())
        return control ~= nil and control.invoke == nil
    end

    function handle.navigate(step)
        if not active then return false end
        local controls = all_controls()
        if #controls == 0 then return false end
        local _, previous = focused_control(controls)
        previous = previous or (step > 0 and 0 or 1)
        focus_control(controls[(previous - 1 + step) % #controls + 1])
        return true
    end

    function handle.activate()
        if not active then return false end
        local control = focused_control(all_controls())
        return control ~= nil and control.invoke ~= nil and invoke(control)
    end

    function handle.close()
        if not active then return end
        active = false
        for _, id in ipairs(events) do game.off(id) end
        overlay:RemoveFromHierarchy()
        if on_close then on_close() end
    end

    function handle.back()
        if not active then return end
        if state == "select" then
            handle.close()
        else
            state = "select"
            notice.text = ""
            render()
        end
    end

    local function selection_info()
        local kinds, total = selected_amounts(selected)
        local room = snapshot.free + (snapshot.energy > 0 and 1 or 0)
        local summary = text("已选 ", "Selected ") .. kinds .. text(" 种 · ", " types · ") .. tone(total)
            .. text("    能量元 ", "    Energy Cells ") .. snapshot.energy
        if not sending then
            summary = summary .. text("    可取回 ", "    Capacity ") .. tone(math.max(0, room))
        end
        meters.text = summary
        if total <= 0 then return false, text("请选择要转运的货物。", "Select cargo to transfer.") end
        if snapshot.energy < 1 then
            return false, text("货舱里至少需要 1 个能量元。", "Carry at least one Energy Cell in your hold.")
        end
        if not sending and total > room then
            return false, text("货舱还差 ", "Cargo hold needs ") .. tone(total - room)
                .. text("。", " more space.")
        end
        return true
    end

    local function refresh_snapshot()
        local fresh = cargo.snapshot(direction)
        if not fresh then return end
        snapshot = fresh
        ordered = sorted_rows(snapshot.rows)
        cached_details = {}
        local kept = {}
        for _, row in ipairs(ordered) do
            if selected[row.id] then kept[row.id] = math.min(selected[row.id], row.amount) end
        end
        selected = kept
    end

    local function review()
        local allowed, why = selection_info()
        if not allowed then
            notice.text = why
            return
        end
        state = "review"
        notice.text = text("本批转运消耗 1 个能量元", "This transfer costs 1 Energy Cell")
        render()
    end

    local function commit()
        if not active or state ~= "review" then return end
        local ok, message, result = cargo.commit(direction, selected, snapshot)
        if not ok then
            refresh_snapshot()
            state = "select"
            render()
            notice.text = message
            return
        end
        handle.close()
        if on_complete then on_complete(result) end
    end

    local function select_commodities()
        local commodities = {}
        for _, item in ipairs(ordered) do
            if item.commodity then commodities[item.id] = item.amount end
        end
        if next(commodities) == nil then
            notice.text = text("没有可寄存的商品或材料。", "No commodities are available to send.")
            return
        end
        selected = commodities
        review()
        if state == "select" then render_rows(true) end
    end

    local function thumbnail(parent, item, large)
        local image = group(parent, {
            width = large and 124 or 92, height = large and 62 or 46, flexShrink = 0,
            marginRight = 12, unityBackgroundScaleMode = "ScaleToFit",
        }, "row-icon")
        image.name = "remote-transport-item-icon-" .. item.id
        image.pickingMode = picking.Ignore
        if icons[item.id] == nil then
            local ok, icon = pcall(game.call, item_info, "ItemIcon", item.id)
            icons[item.id] = ok and icon or false
        end
        if icons[item.id] then game.style(image, { backgroundImage = icons[item.id] }) end
        return image
    end

    local function item_identity(parent, item)
        thumbnail(parent, item)
        local titles = group(parent, { flexGrow = 1, flexShrink = 1, minWidth = 0, overflow = "Hidden" })
        titles.pickingMode = picking.Ignore
        label(titles, item.name, {
            fontSize = 21, color = colors.ink, unityTextAlign = "MiddleLeft",
            whiteSpace = "nowrap", overflow = "Hidden", textOverflow = "Ellipsis",
        }, "row-name")
        label(titles, item.category or category_name(cargo_kind(item)), {
            fontSize = 16, color = colors.muted, unityTextAlign = "MiddleLeft", whiteSpace = "nowrap",
            overflow = "Hidden", textOverflow = "Ellipsis",
        }, "row-sub-text")
    end

    local function read_item_info(item)
        local cached = cached_details[item.id]
        if cached ~= nil then return cached or nil end
        local loaded, result = pcall(function()
            if not native_info then
                -- Keep the stock renderer hidden. Its formatted stat tuples are
                -- exposed as labels in the window, which Lua can read directly.
                local info_type = game.type("GoF2Remake.UI.ItemInfoWindow")
                local host = group(nil, { display = "None" })
                host.pickingMode = picking.Ignore
                native_info = info_type.__new(nil, host)
                overlay:Add(host)
            end
            local location = snapshot.location
            local layout = location and location.Layout
            native_info:ShowItem(snapshot.db, item.id, layout and layout.systemIndex or -1, false, 0)
            if not native_info.IsOpen then return nil end

            local stats = game.field(native_info, "stats")
            local rows = {}
            for index = 0, stats.childCount - 1 do
                local row = stats:ElementAt(index)
                rows[#rows + 1] = { row:ElementAt(0).text, row:ElementAt(1).text }
            end
            return {
                name = game.field(native_info, "nameLabel").text,
                category = game.field(native_info, "subLabel").text,
                desc_title = game.field(native_info, "descTitle").text,
                description = game.field(native_info, "text").text,
                stats = rows
            }
        end)
        if native_info and native_info.IsOpen then native_info:Close() end
        if not loaded then game.log("Remote transport item info: " .. tostring(result)) end
        cached_details[item.id] = loaded and result or false
        return cached_details[item.id] or nil
    end

    local function update_detail_summary()
        if not detail_summary then return end
        detail_summary.text = text("可用 ", "Available ") .. tone(inspected.amount)
            .. text("    已选 ", "    Selected ") .. tone(selected[inspected.id] or 0)
    end

    local function inspect(item, force)
        if inspected == item and not force then return end
        local previous = inspected and rows_by_id[inspected.id]
        inspected = item
        local current = item and rows_by_id[item.id]
        if previous then previous.update() end
        if current and current ~= previous then current.update() end
        render_details()
    end

    local function set_amount(item, count)
        selected[item.id] = count > 0 and count or nil
        selection_info()
        notice.text = ""
        if only_selected and count == 0 then
            render_rows()
            focus_control(row_controls[1] or bottom_controls[1])
            return
        end
        local row = rows_by_id[item.id]
        if row then row.update() end
        if inspected == item and amount_input then
            amount_input.value = tostring(count)
            update_detail_summary()
        end
    end

    local function transfer_row(item)
        local strip = group(list, { flexDirection = "row", alignItems = "center",
            backgroundColor = colors.row, marginBottom = 3, minHeight = 59 })
        local row, control = button(strip, "", function() inspect(item) end, row_controls)
        control.row = true
        control.item = item
        row.name = "remote-transport-item-" .. item.id
        row.tooltip = item.name
        game.style(row, { flexGrow = 1, flexShrink = 1, flexDirection = "row", alignItems = "center",
            justifyContent = "FlexStart", minWidth = 0, marginLeft = 0, marginRight = 0, paddingLeft = 8, paddingRight = 10,
            borderLeftWidth = 3, borderTopWidth = 0, borderRightWidth = 0, borderBottomWidth = 0,
            borderTopLeftRadius = 0, borderTopRightRadius = 0, borderBottomLeftRadius = 0, borderBottomRightRadius = 0,
            minHeight = 59 })
        item_identity(row, item)
        local amount = label(row, "", { color = colors.ink, fontSize = 18, unityTextAlign = "MiddleRight",
            minWidth = 54, whiteSpace = "nowrap" }, "gof-semibold")
        local select, select_control
        if state == "select" then
            select, select_control = button(strip, "", function()
                set_amount(item, selected[item.id] and 0 or item.amount)
            end, row_controls)
            select.name = "remote-transport-select-" .. item.id
            select_control.item = item
            game.style(select, { width = 44, minWidth = 44, flexShrink = 0, paddingLeft = 0, paddingRight = 0, fontSize = 22 })
        end
        local function update()
            local picked = selected[item.id]
            control.inspected = inspected and inspected.id == item.id
            local color = control.inspected and colors.inspected or colors.row
            game.style(strip, { backgroundColor = color })
            game.style(row, { backgroundColor = colors.clear })
            highlight(control, highlighted == control)
            amount.text = state == "review" and tone(picked)
                or picked and (picked .. " / " .. tone(item.amount)) or tone(item.amount)
            if select then
                select.text = picked and "✓" or "+"
                select.tooltip = picked and text("移出清单", "Remove from list") or text("整组选中", "Select entire stack")
                game.style(select, { backgroundColor = picked and colors.selected or colors.action })
            end
        end
        rows_by_id[item.id] = { item = item, control = control, update = update }
        update()
    end

    -- The native inventory separates major groups, and shows each item's own
    -- category under the name. Filters and searches never discard selections.
    render_rows = function(force_details)
        list:Clear()
        row_controls, rows_by_id = {}, {}
        local needle = query:lower()
        local first, heading
        for _, item in ipairs(ordered) do
            local kind = cargo_kind(item)
            local selected_for_review = state == "review" and selected[item.id]
            local matches_filter = state == "select" and (filter_kind < 0 or filter_kind == kind)
                and (not only_selected or selected[item.id])
                and (item.name:lower():find(needle, 1, true) or (item.category or ""):lower():find(needle, 1, true))
            if selected_for_review or matches_filter then
                if heading ~= kind then
                    heading = kind
                    label(list, category_name(kind), { fontSize = 19, color = colors.cyan,
                        marginLeft = 14, marginTop = 9, marginBottom = 4 }, "gof-semibold")
                end
                transfer_row(item)
                first = first or item
            end
        end
        if not first then
            local empty = #ordered == 0 and text("没有可转运的货物。", "No cargo is available to transfer.")
                or text("没有匹配的物品。", "No matching cargo.")
            label(list, empty, { fontSize = 20, color = colors.muted, marginTop = 20, marginLeft = 18 })
        end
        local retained = inspected and rows_by_id[inspected.id]
        inspect(retained and retained.item or first, force_details)
    end

    local function update_query()
        if state ~= "select" or not search_field then return end
        local updated = search_field.value:gsub("^%s+", ""):gsub("%s+$", "")
        if updated ~= query then
            query = updated
            notice.text = ""
            render_rows()
        end
    end

    render_details = function()
        detail_controls = {}
        detail_summary, amount_input = nil, nil
        detail_scroll:Clear()
        detail_actions:Clear()
        local item = inspected
        local editing = item ~= nil and state == "select"
        game.style(detail_actions, { display = editing and "Flex" or "None" })
        if not item then
            label(detail_scroll, text("选中一条物品可查看资料。", "Choose an item to view its information."),
                { color = colors.muted, fontSize = 20, marginTop = 10, whiteSpace = "Normal" })
            return
        end
        local bar = detail_scroll.verticalScroller
        bar.value = bar.lowValue
        local data = read_item_info(item)
        local identity = group(detail_scroll, { flexDirection = "row", alignItems = "center",
            paddingBottom = 12, borderBottomWidth = 1, borderBottomColor = colors.line })
        thumbnail(identity, item, true)
        local titles = group(identity, { flexGrow = 1, flexShrink = 1, minWidth = 0 })
        label(titles, data and data.name or item.name, { fontSize = 26, color = colors.ink,
            whiteSpace = "Normal", unityTextAlign = "MiddleLeft" }, "gof-semibold").name = "remote-transport-detail-name"
        label(titles, data and data.category or item.category or category_name(cargo_kind(item)), {
            fontSize = 17, color = colors.muted, whiteSpace = "Normal",
        }).name = "remote-transport-detail-category"
        detail_summary = label(detail_scroll, "", { color = colors.cyan, marginTop = 10, marginBottom = 8,
            fontSize = 18, whiteSpace = "Normal" }, "gof-semibold")
        detail_summary.name = "remote-transport-detail-availability"
        update_detail_summary()

        if data then
            for _, stat in ipairs(data.stats) do
                local row = group(detail_scroll, { flexDirection = "row", alignItems = "center", minHeight = 34,
                    borderBottomWidth = 1, borderBottomColor = colors.line })
                row.name = "remote-transport-detail-stat"
                label(row, stat[1], { flexGrow = 1, flexShrink = 1, minWidth = 0,
                    color = colors.muted, fontSize = 17, whiteSpace = "Normal" })
                label(row, stat[2], { maxWidth = "55%", flexShrink = 1, marginLeft = 10, color = colors.ink,
                    fontSize = 18, whiteSpace = "Normal", unityTextAlign = "MiddleRight" }, "gof-semibold")
            end
            if data.description ~= "" then
                label(detail_scroll, data.desc_title, { marginTop = 14, marginBottom = 4,
                    color = colors.cyan, fontSize = 18 }, "gof-semibold")
                label(detail_scroll, data.description, { color = colors.ink, fontSize = 18,
                    whiteSpace = "Normal" }).name = "remote-transport-detail-description"
            end
        else
            label(detail_scroll, text("无法读取该物品的属性和说明。", "This item's information could not be opened."),
                { color = colors.muted, fontSize = 18, whiteSpace = "Normal" }).name = "remote-transport-detail-description"
        end

        if not editing then return end
        label(detail_actions, text("数量", "Quantity"), { marginRight = 4, color = colors.muted, fontSize = 18 })
        local input = field(detail_actions, tostring(selected[item.id] or item.amount), detail_controls)
        amount_input = input
        input.name = "remote-transport-amount"
        game.style(input, { flexGrow = 0, minWidth = 60, width = 84 })
        local function adjust(delta)
            local count = math.floor(tonumber(input.value) or 0)
            input.value = tostring(math.max(0, math.min(item.amount, count + delta)))
        end
        button(detail_actions, "−1", function() adjust(-1) end, detail_controls)
        button(detail_actions, "+1", function() adjust(1) end, detail_controls)
        button(detail_actions, text("最大", "Max"), function() input.value = tostring(item.amount) end, detail_controls)
        local apply = button(detail_actions, text("设定数量", "Set quantity"), function()
            if inspected ~= item or state ~= "select" then return end
            local count = tonumber(input.value:match("^%s*(%d+)%s*$"))
            if not count or count > item.amount then
                notice.text = text("请输入可用范围内的整数。", "Enter a whole quantity within the available range.")
                return
            end
            set_amount(item, count)
        end, detail_controls)
        apply.name = "remote-transport-apply-amount"
    end

    function handle.navigate_side(step)
        if not active then return false end
        if step > 0 then
            local control = focused_control(all_controls())
            if control and control.item then inspect(control.item) end
            local apply = detail_controls[#detail_controls]
            if apply then focus_control(apply) end
            return apply ~= nil
        end
        local row = inspected and rows_by_id[inspected.id]
        if not row then return false end
        focus_control(row.control)
        return true
    end

    function handle.scroll_details(step)
        if not active or not inspected then return false end
        local bar = detail_scroll.verticalScroller
        bar.value = math.max(bar.lowValue, math.min(bar.highValue, bar.value + step * 150))
        return true
    end

    local function render_selection()
        local tabs = group(tools, {
            flexDirection = "row", flexWrap = "wrap", alignItems = "center",
            borderBottomWidth = 1, borderBottomColor = colors.line, paddingTop = 4,
        })
        local category_buttons = {}
        local function refresh_tabs()
            for kind = -1, 4 do
                local current = category_buttons[kind]
                game.style(current.node, { color = kind == filter_kind and "#ffffff" or colors.muted,
                    borderBottomColor = kind == filter_kind and colors.amber or colors.clear })
            end
        end
        for kind = -1, 4 do
            local id = kind
            local tab, control = button(tabs, category_name(id), function()
                filter_kind = id
                refresh_tabs()
                render_rows()
            end, top_controls)
            control.active_tab = function() return id == filter_kind end
            category_buttons[id] = control
            game.style(tab, { backgroundColor = colors.clear, borderTopWidth = 0,
                borderLeftWidth = 0, borderRightWidth = 0, borderBottomWidth = 3, fontSize = 19 })
        end
        refresh_tabs()
        local toolbar = group(tools, { flexDirection = "row", flexWrap = "wrap", alignItems = "center", marginTop = 7, marginBottom = 4 })
        label(toolbar, text("搜索", "Search"), { fontSize = 18, color = colors.muted })
        search_field = field(toolbar, query, top_controls)
        search_field.tooltip = text("按物品名称或类别搜索", "Filter by item name or category")
        button(toolbar, text("清除搜索", "Clear search"), function()
            search_field.value = ""
            update_query()
        end, top_controls)
        local selected_filter
        selected_filter = button(toolbar, only_selected and text("正在看已选", "Showing selected")
            or text("只看已选", "Selected only"), function()
            only_selected = not only_selected
            selected_filter.text = only_selected and text("正在看已选", "Showing selected") or text("只看已选", "Selected only")
            game.style(selected_filter, { backgroundColor = only_selected and colors.selected or colors.action })
            render_rows()
        end, top_controls)
        game.style(selected_filter, { backgroundColor = only_selected and colors.selected or colors.action })
        if sending then
            button(toolbar, text("寄存全部商品和材料", "Send all commodities"), select_commodities, top_controls)
        end
        render_rows(true)
        button(actions, text("清空选择", "Clear selection"), function()
            selected = {}
            notice.text = ""
            selection_info()
            render_rows(true)
        end, bottom_controls)
        button(actions, text("取消", "Cancel"), handle.close, bottom_controls)
        button(actions, text("核对清单", "Review"), review, bottom_controls, true)
    end

    local function render_review()
        render_rows(true)
        button(actions, text("返回修改", "Back"), handle.back, bottom_controls)
        button(actions, sending and text("确认寄存", "Send cargo") or text("确认取回", "Retrieve cargo"), commit, bottom_controls, true)
    end

    render = function()
        highlighted = nil
        search_field = nil
        top_controls, bottom_controls = {}, {}
        tools:Clear()
        actions:Clear()
        selection_info()
        if state == "review" then
            render_review()
        else
            render_selection()
        end
        if overlay.parent then
            local row = inspected and rows_by_id[inspected.id]
            local focus = state == "select" and (row and row.control or top_controls[1]) or bottom_controls[1]
            if focus then focus_control(focus) end
        end
    end

    local attached, failure = pcall(function()
        render()
        events[#events + 1] = game.uiEvent(overlay, "FocusInEvent", function(e)
            local target = game.field(e, "target")
            local current = focused_control(all_controls(), target)
            if highlighted ~= current then
                highlight(highlighted, false)
                highlighted = current
                highlight(current, true)
            end
        end)
        events[#events + 1] = game.on("lateUpdate", update_query)
        root:Add(overlay)
        focus_control(row_controls[1] or top_controls[1])
    end)
    if not attached then
        handle.close()
        game.log("Remote transport panel initialization: " .. tostring(failure))
        return nil, text("无法打开货物清单。", "The cargo list could not be opened.")
    end
    return handle
end

RemoteTransportPicker = { open = open }
