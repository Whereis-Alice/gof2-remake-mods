-- GoF2 Re 撞击伤害计算显示 1.0.2.
local diagnostics = require("lib.diagnostics")
local eventName = "gof2_collision_damage:manual_hit_v1"
local label, mountedRoot, pendingText
local remaining, retry = 0, 0
local warned = false

local function detach()
    if label then pcall(game.call,label,"RemoveFromHierarchy") end
    label, mountedRoot = nil, nil
end

local function mount()
    if not pendingText or game.scene() ~= "Space" then return false end
    local ok, hud = pcall(game.findOne,"FlightHud")
    if not ok or not hud then return false end
    local found, root = pcall(game.field,hud,"root")
    if not found or not root then return false end
    if not label then
        label = Label.__new(pendingText)
        -- PickingMode.Ignore is a public Unity enum; this label is read-only.
        pcall(function() label.pickingMode=game.field("UnityEngine.UIElements.PickingMode","Ignore") end)
    end
    if mountedRoot ~= root or label.parent ~= root then
        if label.parent then pcall(game.call,label,"RemoveFromHierarchy") end
        local added = pcall(function() root:Add(label) end)
        if not added then return false end
        game.style(label, {
            position="absolute", top=52, left=24, width=800, maxWidth="90%",
            whiteSpace="normal", color="#ffffff", fontSize=16,
            backgroundColor="#17212b", paddingTop=10, paddingBottom=10,
            paddingLeft=12, paddingRight=12,
        })
        mountedRoot = root
    end
    label.text = pendingText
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
    local ok,text = pcall(diagnostics.format,{...})
    if not ok then
        pcall(game.log,"GoF2 Re 撞击伤害计算显示",tostring(text))
        return
    end
    pendingText = text
    remaining, retry = 9, 0
    safeMount()
end)

game.on("space",function()
    if remaining > 0 then safeMount() end
end)

game.on("scene",function(scene)
    if scene ~= "Space" then
        detach()
        pendingText = nil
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
        pendingText = nil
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
    pendingText = nil
    remaining, retry = 0, 0
end)
