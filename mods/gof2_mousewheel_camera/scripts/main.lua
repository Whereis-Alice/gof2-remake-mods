-- GoF2 Re 滚轮自由镜头 1.0.2. Keep native camera placement and ship controls.
local zoom=require("lib.zoom")
local adapter=require("lib.adapter").new(game)
local defaults=game.readJson("data/settings.json") or {}
local function settings()
    local raw={}
    for key,value in pairs(defaults) do raw[key]=value end
    for key,value in pairs(game.config) do if defaults[key]~=nil then raw[key]=value end end
    local config=zoom.sanitize(raw)
    config.enabled=raw.enabled~=false
    config.rememberShips=raw.rememberShips~=false
    config.resetOnShortcut=raw.resetOnShortcut~=false
    return config
end
local camera=require("lib.camera").new(adapter,settings(),game.config,zoom)
local handles={}
local failureShown=false
local function guarded(original,fn,...)
    local args=table.pack(...)
    local called,cached=false,nil
    local function once(...)
        if called and cached then return table.unpack(cached,1,cached.n) end
        called=true; cached=table.pack(original(...))
        return table.unpack(cached,1,cached.n)
    end
    local result=table.pack(pcall(fn,once,table.unpack(args,1,args.n)))
    if result[1] then return table.unpack(result,2,result.n) end
    pcall(camera.fail,result[2])
    camera.ready=false
    if not failureShown then
        failureShown=true
        adapter.notice("滚轮自由镜头已恢复原生控制；F8 查看状态。")
    end
    if called then
        if cached then return table.unpack(cached,1,cached.n) end
        error(result[2])
    end
    return original(table.unpack(args,1,args.n))
end
local function install(class,method,fn,signature)
    local ok,handle=pcall(game.patch,class,method,fn,signature)
    if not ok then adapter.log("无法接入 "..class.."."..method..": "..tostring(handle)); return false end
    handles[#handles+1]=handle; return true
end
local ready=true
ready=install("GoF2Remake.Flight.ShipController","ReadInput",function(original,self)
    return guarded(original,camera.withInput,self)
end) and ready
ready=install("GoF2Remake.UI.MouseWheel","Steps",function(original,mouse)
    return guarded(original,camera.wheel,mouse)
end,"Mouse") and ready
ready=install("GoF2Remake.Flight.ChaseCamera","LateUpdate",function(original,self)
    return guarded(original,function(o,s) return camera.wrap(o,s,true) end,self)
end) and ready
ready=install("GoF2Remake.Flight.ChaseCamera","Snap",function(original,self)
    return guarded(original,function(o,s) return camera.wrap(o,s,false) end,self)
end) and ready
camera.ready=ready
if not ready then
    for _,handle in ipairs(handles) do pcall(game.off,handle) end
    handles={}; adapter.log("接口未全部就绪，保留原生镜头和滚轮行为。")
end
for _,event in ipairs({"scene","space","station","gameLoaded","playerDestroyed"}) do
    game.on(event,function() camera.resetScene() end)
end
game.on("saving",function() camera.flush() end)
game.on("stop",function() camera.ready=false; camera.resetScene() end)
local function statusText()
    local chase=adapter.camera()
    local live=chase and adapter.allowed(chase)
    local reason=live and "主追踪镜头就绪" or (adapter.blockReason and adapter.blockReason(chase) or "暂不接管")
    local frame=adapter.frame()
    if live and camera.ready and camera.lastCallbackFrame and frame-camera.lastCallbackFrame>2 then
        reason="未收到镜头更新，请重新启用模组"
    end
    return string.format("滚轮自由镜头 1.0.2：%s；接口%s；%s；倍率 %.2f；最近滚轮 %.2f；异常 %d。",
        camera.config.enabled and "开启" or "关闭",camera.ready and "就绪" or "已恢复原生",
        reason,camera.lastScale,camera.lastWheel or 0,camera.errors)
end
game.on("update",function()
    if adapter.statusRequested and adapter.statusRequested() then adapter.notice(statusText()) end
end)
game.addCommand("gof2camera",function(args)
    local command,value=tostring(args or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command=(command or ""):lower()
    if command=="on" or command=="off" then
        game.config.enabled=command=="on"; camera.config=settings()
        if command=="off" then camera.resetScene() end
        game.saveConfig()
    elseif command=="reset" then
        if not camera.resetScale() then return "请进入单人飞行后重置镜头。" end
        camera.flush()
    elseif command=="scale" then
        if not camera.setScale(tonumber(value)) then
            return string.format("请在单人飞行中设置 %.2f 到 %.2f 的倍率。",camera.config.minScale,camera.config.maxScale)
        end
        camera.flush()
    elseif command=="speed" then
        local n=tonumber(value)
        if not n or n~=n or n<0.005 or n>1 then return "speed 范围为 0.005 到 1，例如 /gof2camera speed 0.12" end
        game.config.scrollSensitivity=n; camera.config=settings(); game.saveConfig()
    elseif command~="status" and command~="" then
        return "/gof2camera status | on | off | reset | scale 倍率 | speed 灵敏度"
    end
    return statusText()
end)
adapter.log("1.0.2 已加载；滚轮上拉近、下拉远；Home 恢复，F8 查看状态。")
