-- GoF2 Re 撞击伤害计算显示 1.0.4.
local diagnostics = require("lib.diagnostics")
local eventName = "gof2_collision_damage:manual_hit_v1"
local panel, summaryLabel, configLabel, detailLabel, mountedRoot, pendingSummary, pendingConfig, pendingDetails
local remaining, retry = 0, 0
local warned = false

local function detach()
    if panel then pcall(game.call,panel,"RemoveFromHierarchy") end
    panel, summaryLabel, configLabel, detailLabel, mountedRoot = nil, nil, nil, nil, nil
end

local function mount()
    if not pendingSummary or game.scene() ~= "Space" then return false end
    local ok, hud = pcall(game.findOne,"FlightHud")
    if not ok or not hud then return false end
    local found, root = pcall(game.field,hud,"root")
    if not found or not root then return false end
    if not panel then
        panel = VisualElement.__new()
        summaryLabel = Label.__new(pendingSummary)
        configLabel = Label.__new(pendingConfig or "")
        detailLabel = Label.__new(pendingDetails or "")
        panel:Add(summaryLabel)
        panel:Add(configLabel)
        panel:Add(detailLabel)
        -- This is a read-only panel and must not capture flight controls.
        local ok,ignore = pcall(game.field,"UnityEngine.UIElements.PickingMode","Ignore")
        if ok then
            pcall(function() panel.pickingMode=ignore end)
            pcall(function() summaryLabel.pickingMode=ignore end)
            pcall(function() configLabel.pickingMode=ignore end)
            pcall(function() detailLabel.pickingMode=ignore end)
        end
    end
    if mountedRoot ~= root or panel.parent ~= root then
        if panel.parent then pcall(game.call,panel,"RemoveFromHierarchy") end
        local added = pcall(function() root:Add(panel) end)
        if not added then return false end
        game.style(panel, {
            position="absolute", right=24, bottom=24, width=800, maxWidth="90%",
            backgroundColor="#17212B99", paddingTop=12, paddingBottom=12,
            paddingLeft=14, paddingRight=14,
        })
        game.style(summaryLabel, {
            whiteSpace="normal", color="#ffd28c", fontSize=20, marginBottom=6,
        })
        game.style(configLabel, {
            whiteSpace="normal", color="#bce6ff", fontSize=16, marginBottom=10,
        })
        game.style(detailLabel, {
            whiteSpace="normal", color="#ffffff", fontSize=14,
        })
        mountedRoot = root
    end
    summaryLabel.text = pendingSummary
    configLabel.text = pendingConfig or ""
    detailLabel.text = pendingDetails or ""
    return true
end

local function safeMount()
    local ok,err=pcall(mount)
    if not ok and not warned then
        warned=true
        pcall(game.log,"GoF2 Re 撞击伤害计算显示","HUD 挂载失败，将自动重试："..tostring(err))
    end
end

game.on(eventName,function(...)
    local ok,text,detail = pcall(diagnostics.format,{...})
    if not ok then
        pcall(game.log,"GoF2 Re 撞击伤害计算显示",tostring(text))
        return
    end
    pendingSummary = diagnostics.summary(detail)
    pendingConfig = diagnostics.configuration(detail)
    pendingDetails = text
    remaining, retry = 9, 0
    safeMount()
end)

game.on("space",function()
    if remaining > 0 then safeMount() end
end)

game.on("scene",function(scene)
    if scene ~= "Space" then
        detach()
        pendingSummary, pendingConfig, pendingDetails = nil, nil, nil
        remaining, retry = 0, 0
    elseif remaining > 0 then
        safeMount()
    end
end)

game.on("update",function(dt)
    if remaining <= 0 then return end
    if type(dt)=="number" and dt>0 then remaining=remaining-dt end
    if remaining <= 0 then
        detach()
        pendingSummary, pendingConfig, pendingDetails = nil, nil, nil
        remaining, retry = 0, 0
        return
    end
    retry = retry - (type(dt)=="number" and math.max(0,dt) or 0)
    if retry <= 0 then
        retry = 0.25
        safeMount()
    end
end)

game.on("stop",function()
    detach()
    pendingSummary, pendingConfig, pendingDetails = nil, nil, nil
    remaining, retry = 0, 0
end)
