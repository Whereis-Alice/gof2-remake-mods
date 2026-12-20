-- GoF2 Re 冲撞作战系统 2.1.1. Lua 5.2 / MoonSharp, single player.
local adapter=require("lib.native").attach(require("lib.adapter").new(game),game)
local balance=require("lib.balance")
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
    c.teleportSpeedMps=number("teleportSpeedMps",3000,1500,10000)
    c.refreshSeconds=number("refreshSeconds",0.25,0.1,1)
    c.contactSkinMeters=number("contactSkinMeters",0.12,0,0.25)
    c.maxCandidates=math.floor(number("maxCandidates",4,1,4))
    c.maxNativeTests=math.floor(number("maxNativeTests",16,1,16))
    c.soundVolume=number("soundVolume",1,0,1.5)
    c.effectScale=number("effectScale",1,0,1.5)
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
local runtime=require("lib.runtime").new(adapter,settings(),nil,balance)
runtime.feedback=require("lib.feedback").new(game,adapter,runtime)
local equipment=require("lib.ram_equipment").new(game,adapter,runtime)
runtime.setGuidedContactClassifier(equipment.isGuidedTarget)
local handles={}
local function pause()
    pcall(equipment.reset)
    equipment.ready=false
    runtime.ready=false
    runtime.reset(false)
end
local function safe(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then
        runtime.statistics.errors=runtime.statistics.errors+1
        adapter.warn("runtime",err)
        pause()
        adapter.notice("冲撞作战系统已暂停：脚本接口异常，请查看模组日志。")
    end
end
local function install(class,method,fn,signature)
    local ok,handle=pcall(game.patch,class,method,fn,signature)
    if not ok then adapter.log("无法安装补丁 "..class.."."..method..": "..tostring(handle)); return false end
    handles[#handles+1]=handle
    return true
end
-- The native original is called at most once, including failed frames.
local function protect(fn,original,...)
    local called=false
    local function once(...) called=true; return original(...) end
    local result=table.pack(pcall(fn,once,...))
    if not result[1] then
        runtime.statistics.errors=runtime.statistics.errors+1
        pause()
        adapter.warn("native-runtime",result[2])
        if not called then return original(...) end
        error(result[2])
    end
    return table.unpack(result,2,result.n)
end
local ready=true
ready=install("GoF2Remake.Flight.PlayerCollision","Update",function(original,self)
    return protect(runtime.nativeUpdate,original,self)
end) and ready
ready=install("GoF2Remake.Flight.PlayerCollision","CheckHulls",function(original,self,landmarks)
    return protect(runtime.checkHulls,original,self,landmarks)
end) and ready
ready=install("GoF2Remake.Flight.Obstacle","PushOut",function(original,self,position)
    return protect(runtime.volume,original,self,position)
end) and ready
ready=install("GoF2Remake.Flight.PlayerCollision","Ram",function(original,self,normal)
    return protect(runtime.ram,original,self,normal)
end) and ready
runtime.ready=ready
if not ready then
    for _,handle in ipairs(handles) do pcall(game.off,handle) end
    handles={}
    adapter.log("本机接口不兼容，模组未接管任何原生碰撞处理。")
end
local equipmentReady=true
equipmentReady=install("GoF2Remake.Flight.PlayerDevices","Attach",function(original,player,db,target,weapons)
    local devices=original(player,db,target,weapons)
    if devices then
        local ok,err=pcall(equipment.promote,devices)
        if not ok then adapter.warn("device-order",err) end
    end
    return devices
end,"GameObject, Database, Target, WeaponSystem") and equipmentReady
equipmentReady=install("GoF2Remake.Flight.PlayerDevices","CanFire",function(original,self,entry)
    return protect(equipment.canFire,original,self,entry)
end) and equipmentReady
equipmentReady=install("GoF2Remake.Flight.PlayerDevices","Fire",function(original,self,entry)
    return protect(equipment.fire,original,self,entry)
end) and equipmentReady
equipmentReady=install("GoF2Remake.Flight.PlayerDevices","End",function(original,self,entry)
    return protect(equipment.ending,original,self,entry)
end) and equipmentReady
equipmentReady=install("GoF2Remake.Flight.PlayerDevices","Use",function(original,self,slot,longRange)
    return protect(equipment.use,original,self,slot,longRange)
end,"int, bool") and equipmentReady
local turnGuidanceReady=install("GoF2Remake.Flight.FlightModel","get_TurnScale",function(original,self)
    return protect(equipment.turnScale,original,self)
end)
equipment.turnReady=turnGuidanceReady
if not turnGuidanceReady then adapter.log("无法加强冲撞制导转向；设备仍使用原生飞行转向。") end
equipment.ready=ready and equipmentReady
if ready and not equipmentReady then
    equipment.reset()
    adapter.log("原生主动设备接口不兼容，制导冲撞装备暂停；请查看模组日志。")
end
game.on("update",function(dt) safe(equipment.tick,dt) end)
game.on("lateUpdate",function(dt) safe(runtime.tick,dt) end)
game.on("database",function(db) safe(equipment.database,db) end)
for _,event in ipairs({"scene","space","station","gameLoaded","playerDestroyed"}) do
    local enteringSpace=event=="space"
    game.on(event,function()
        equipment.reset(); runtime.reset(true)
        if enteringSpace and runtime.ready and runtime.config.enabled then
            local ok,err=pcall(function()
                if runtime.active() then runtime.feedback.preload() end
            end)
            if not ok then adapter.warn("ram-audio-preload",err) end
        end
    end)
end
game.on("stop",function() equipment.ready=false; equipment.reset(); runtime.ready=false; runtime.reset(true) end)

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
        game.saveConfig(); equipment.reset(); runtime.config=settings(); runtime.reset(false)
    end
    local s=runtime.statistics
    local n=adapter.nativeStatistics or {}
    local e=equipment.status()
    local phases={pending="等待飞行恢复",recovery="撞后恢复",charging="校准中",dashing="制导中",idle="待机"}
    local equipmentPhase=phases[e.phase] or e.phase
    return string.format("冲撞作战系统 2.1.1：%s；接口%s；模式%s；候选 %d；结算 %d；本帧细检 %d/16、体积查询 %d；冲撞器%s；异常 %d。",
        runtime.config.enabled and "开启" or "关闭",runtime.ready and "就绪" or "未接管",
        tostring(n.mode or "未知"),n.candidates or 0,s.hits,s.nativeTests,s.volumeQueries or 0,equipmentPhase,s.errors+(e.errors or 0))
end)
adapter.log(string.format("2.1.1 已加载。敌我撞击基础倍率 %.2f，最终倍率 %.2f。",
    runtime.config.damageMultiplier,runtime.config.ramDamageMultiplier))
