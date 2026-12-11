-- GoF2 Re 敌我碰撞伤害 1.0.0. Lua 5.2 / MoonSharp; single player only.
local adapter=require("lib.adapter").new(game)
local balance=require("lib.balance")
local geometry=require("lib.geometry")
local defaults=game.readJson("data/settings.json") or {}
local saved=game.config
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function settings()
    local raw={}
    for k,v in pairs(defaults) do raw[k]=v end
    for k,v in pairs(saved) do if defaults[k]~=nil then raw[k]=v end end
    local c=balance.sanitizeConfig(raw)
    local function number(key,base,lo,hi)
        local n=raw[key]
        return finite(n) and math.max(lo,math.min(hi,n)) or base
    end
    c.enabled=raw.enabled~=false; c.debug=raw.debug==true
    c.graceSeconds=number("graceSeconds",0.5,0.5,3)
    c.releaseSeconds=number("releaseSeconds",0.12,0.08,0.5)
    c.activeRangeMeters=number("activeRangeMeters",2500,500,10000)
    c.maxSweepMeters=number("maxSweepMeters",300,50,600)
    c.teleportSpeedMps=number("teleportSpeedMps",3000,1500,10000)
    c.separationSkinMeters=number("separationSkinMeters",0.02,0.001,0.1)
    c.maxCorrectionMeters=number("maxCorrectionMeters",100,5,200)
    c.massOverrides={}
    if type(raw.massOverrides)=="table" then
        for key,value in pairs(raw.massOverrides) do
            local index=tonumber(key)
            if index==nil and type(key)=="string" then
                local ok,result=pcall(game.ship,key)
                if ok and finite(result) and result>=0 then index=result end
            end
            if finite(index) and index>=0 and finite(value) and value>0 then
                c.massOverrides[tostring(index)]=math.max(c.minMass,math.min(c.maxMass,value))
            end
        end
    end
    return c
end
local runtime=require("lib.runtime").new(adapter,settings(),geometry,balance)
local handles={}
local function safe(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then
        runtime.statistics.errors=runtime.statistics.errors+1
        adapter.warn("runtime",err)
        -- Restore all native behavior on a failed frame; never keep suppressing it.
        runtime.reset(false)
        runtime.ready=false
        adapter.notice("敌我碰撞伤害已暂停：脚本接口异常，请查看模组日志。")
    end
end
local function install(class,method,fn)
    local ok,handle=pcall(game.patch,class,method,fn)
    if not ok then adapter.log("无法安装补丁 "..class.."."..method..": "..tostring(handle)); return false end
    handles[#handles+1]=handle
    return true
end
local ready=true
ready=install("GoF2Remake.Flight.ShipController","Update",function(original,self)
    safe(runtime.captureBegin,"player",self)
    original(self)
    safe(runtime.captureEnd,"player",self)
end) and ready
ready=install("GoF2Remake.World.NpcShip","Update",function(original,self)
    safe(runtime.captureBegin,"npc",self)
    original(self)
    safe(runtime.captureEnd,"npc",self)
end) and ready
ready=install("GoF2Remake.Flight.PlayerCollision","Update",function(original,self)
    runtime.nativeUpdate(original,self)
end) and ready
ready=install("GoF2Remake.Flight.PlayerCollision","Solid",function(original,self,body)
    local target=adapter.field(body,"target")
    if target and runtime.handlesNative(target) then return false end
    return original(self,body)
end) and ready
ready=install("GoF2Remake.Flight.Obstacle","Touches",function(original,self,position)
    if runtime.nativeContext~=nil and runtime.handlesNative(adapter.obstacleTarget(self)) then return false,-1 end
    return original(self,position)
end) and ready
ready=install("GoF2Remake.World.NpcShip","SeparateSmepNpcFromPlayer",function(original,self)
    if runtime.suppressSmep(self) then return end
    return original(self)
end) and ready
runtime.ready=ready
if not ready then
    for _,handle in ipairs(handles) do pcall(game.off,handle) end
    handles={}
    adapter.log("本机接口不兼容，模组未接管任何原生碰撞处理。")
end
game.on("lateUpdate",function(dt) safe(runtime.tick,dt) end)
for _,event in ipairs({"scene","space","station","gameLoaded","playerDestroyed"}) do
    game.on(event,function() runtime.reset(true) end)
end
game.on("stop",function() runtime.ready=false; runtime.reset(true) end)

game.addCommand("gof2collision",function(args)
    local command,value=tostring(args or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command=(command or ""):lower()
    if command=="on" or command=="off" then saved.enabled=command=="on"
    elseif command=="debug" and (value=="on" or value=="off") then saved.debug=value=="on"
    elseif command=="cap" then
        local n=tonumber(value)
        if not finite(n) or n<0.01 or n>0.5 then return "cap 范围为 0.01 到 0.50，例如 /gof2collision cap 0.35" end
        saved.maxDamageFraction=n
    elseif command=="reset" then
        for key in pairs(defaults) do saved[key]=nil end
    elseif command~="status" and command~="" then
        return "/gof2collision status | on | off | debug on/off | cap 0.01..0.50 | reset"
    end
    if command~="status" and command~="" then
        game.saveConfig(); runtime.config=settings(); runtime.reset(false)
    end
    local s=runtime.statistics
    return string.format("敌我碰撞伤害 1.0.0：%s；接口%s；单次上限 %.0f%%；结算 %d 次；调试%s；异常 %d 次。",
        runtime.config.enabled and "开启" or "关闭",runtime.ready and "就绪" or "未接管",
        runtime.config.maxDamageFraction*100,s.hits,runtime.config.debug and "开启" or "关闭",s.errors)
end)
adapter.log("1.0.0 已加载；默认玩家与敌舰；单人限定；/gof2collision status 查看状态。")
