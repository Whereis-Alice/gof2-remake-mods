-- GoF2 Remake 2026.12.02 bridge. No persistent save edits or data overrides.
local M = {}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function vec(v)
    if v==nil then return nil end
    local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
    if not ok or not finite(x) or not finite(y) or not finite(z) then return nil end
    return {x=x,y=y,z=z}
end
local function add(a,b) return {x=a.x+b.x,y=a.y+b.y,z=a.z+b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end

function M.new(game)
    local A={game=game, actors={}, templates={}, warned={}}
    local level,playerObject,registrySource,registryCount,registryRows
    local nextRegistry=0
    local contextFrame,contextActive
    local geometryFrame,geometryBuilds
    function A.field(object,name,fallback)
        if object==nil then return fallback end
        -- Unity userdata may expose an integer indexer. A string lookup can
        -- allocate an exception even inside pcall; use the explicit bridge.
        if type(object)=="table" and rawget(object,name)~=nil then return rawget(object,name) end
        local ok,value=pcall(game.field,object,name)
        if ok and value~=nil then return value end
        return fallback
    end
    -- In MoonSharp 3 an empty ... forwarded to a CLR callback can turn
    -- into a third nil argument. Keep parameterless calls fixed-arity.
    function A.call0(object,name)
        local ok,result=pcall(game.call,object,name)
        if ok then return result end
        return nil
    end
    function A.call(object,name,...)
        local ok,value,second,third=pcall(game.call,object,name,...)
        if not ok then return nil end
        return value,second,third
    end
    function A.log(text)
        pcall(game.log,"GoF2 Re 冲撞作战系统",tostring(text))
    end
    function A.notice(text) pcall(game.message,text) end
    function A.emit(name,...)
        if type(game.emit)~="function" then return false end
        local ok,err=pcall(game.emit,name,...)
        if not ok then A.warn("diagnostic-event",err) end
        return ok
    end
    function A.warn(key,text)
        if A.warned[key] then return end
        A.warned[key]=true; A.log(text)
    end
    function A.id(object)
        if object==nil then return nil end
        local instance=A.field(object,"m_InstanceID")
        if finite(instance) and instance~=0 then return instance end
        local ok,value=pcall(function() return object:GetInstanceID() end)
        if ok and value~=nil then return value end
        return A.call0(object,"GetInstanceID") or tostring(object)
    end
    function A.list(value)
        if type(value)=="table" then return value end
        local out={}
        local count=A.field(value,"Count",0)
        if not finite(count) then return out end
        for i=0,math.min(count,256)-1 do
            local ok,v=pcall(game.get,value,i)
            if ok and v~=nil then out[#out+1]=v end
        end
        return out
    end
    function A.component(object,name)
        local ok,result=pcall(game.component,object,name)
        return ok and result or nil
    end
    function A.frame() return A.field("UnityEngine.Time","frameCount",0) end
    function A.dt() return A.field("UnityEngine.Time","deltaTime",0) end
    function A.active(config)
        if config.enabled==false then return false end
        local frame=A.frame()
        if contextFrame==frame then return contextActive end
        contextFrame=frame
        local ok,mode=pcall(game.multiplayer)
        if not ok or mode~="none" then contextActive=false; return false end
        ok,mode=pcall(game.scene)
        if not ok or mode~="Space" then contextActive=false; return false end
        if level==nil then local yes,value=pcall(game.space); if yes then level=value end end
        contextActive=level~=nil
        return contextActive
    end
    function A.alive(actor)
        return actor~=nil and A.field(actor.object,"isActiveAndEnabled",false)
            and A.field(actor.target,"Alive",false)
            and not A.field(actor.target,"phased",false)
    end
    function A.playerAllowed(actor)
        if actor==nil then return false,"玩家飞船尚未就绪。" end
        if not A.field(actor.object,"isActiveAndEnabled",false) then return false,"玩家飞船当前不可用。" end
        if not A.field(actor.target,"Alive",false) then return false,"玩家飞船已失效。" end
        if A.field(actor.target,"phased",false) then return false,"相位状态下无法启动冲撞器。" end
        if actor.collision==nil or actor.health==nil then return false,"玩家飞船的碰撞或生命状态尚未就绪。" end
        if A.field(actor.collision,"off",true) then return false,"玩家飞船的碰撞状态当前不可用。" end
        if A.field(actor.health,"Dead",true) then return false,"玩家飞船已失效。" end
        local cloak=A.field(actor.collision,"cloak")
        if A.field(cloak,"Phasing",false) then return false,"相位状态下无法启动冲撞器。" end
        local mining=A.field(actor.collision,"mining")
        local state=A.field(mining,"State")
        if state~=nil and tostring(state)~="Idle" and state~=0 then return false,"请先结束采矿操作。" end
        -- All docking animations are left to the original game, including Approach.
        local docking=A.field(actor.collision,"docking")
        if A.field(docking,"Busy",false) then return false,"请先结束停靠操作。" end
        if A.field(actor.object,"externalControl",false) or A.field(actor.object,"inputLocked",false) then
            return false,"当前飞行控制被锁定。"
        end
        if A.field(level,"Cutscene",false) then return false,"剧情控制期间无法启动冲撞器。" end
        if A.field(level,"Leaving",false) or A.field(level,"DriveArriving",false)
            or A.field(level,"WarpHolds",false) then return false,"飞船正在离场或跃迁。" end
        return true
    end
    function A.npcAllowed(actor)
        if not A.alive(actor) then return false end
        local npc=actor.object
        if not A.field(actor.target,"hostileToPlayer",false) or not A.field(actor.target,"isShip",false) then return false end
        if A.field(actor.target,"playerProof",false) then return false end
        if A.field(npc,"IsWingman",false) or A.field(npc,"PlayerOwned",false)
            or A.field(npc,"IsTurret",false) or A.field(npc,"Inactive",false)
            or A.field(npc,"Hidden",false) or A.field(npc,"Gone",false) then return false end
        -- A fixed capital hull is a ship; a station/outpost remains an environment object.
        if A.field(npc,"IsFixed",false) and not A.field(actor.spec,"modCapital",false)
            and not A.field(actor.spec,"capitalEnhanced",false) then return false end
        return true
    end
    local function actor(object,kind)
        if object==nil then return nil end
        local id=A.id(object)
        local existing=A.actors[id]
        if existing then
            if kind~="npc" then return existing end
            local current=A.field(object,"Target")
            if current and A.id(current)==existing.targetId then return existing end
        end
        local target,health,collision,spec,model
        if kind=="player" then
            health=A.component(object,"GoF2Remake.Flight.PlayerHealth")
            collision=A.component(object,"GoF2Remake.Flight.PlayerCollision")
            target=A.field(health,"Target")
            model=A.field(object,"visualModel")
        else
            target=A.field(object,"Target")
            spec=A.field(object,"Spec")
            model=A.field(A.field(object,"modelGo"),"transform")
        end
        if target==nil then return nil end
        local result={id=id,object=object,kind=kind,target=target,targetId=A.id(target),health=health,
            collision=collision,spec=spec,transform=A.field(object,"transform"),model=model}
        A.actors[id]=result
        return result
    end
    function A.player()
        if playerObject==nil then
            if level~=nil then playerObject=A.field(level,"Player") end
            if playerObject==nil then local ok,object=pcall(game.player); if ok then playerObject=object end end
        end
        return actor(playerObject,"player")
    end
    function A.npc(object) return actor(object,"npc") end
    function A.near(actor,player,config)
        local p=vec(A.field(player and player.transform,"position"))
        local q=vec(A.field(actor and actor.transform,"position"))
        if not p or not q then return false end
        local radius=A.field(actor.target,"radius",0)
        if not finite(radius) then radius=0 end
        local range=config.activeRangeMeters+math.min(20000,math.max(0,radius)*2)
        return dot(sub(p,q),sub(p,q))<=range*range
    end
    function A.position(actor)
        if not actor or not actor.transform then return nil end
        local ok,x,y,z=pcall(function()
            local p=actor.transform.position
            return p.x,p.y,p.z
        end)
        if not ok or not finite(x) or not finite(y) or not finite(z) then return nil end
        return {x=x,y=y,z=z}
    end
    -- Traffic already owns the NPC list. It changes Count immediately when
    -- ships spawn; only copy its references when that happens or at 4 Hz.
    function A.npcs(clock)
        if registrySource==nil and level~=nil then registrySource=A.field(A.field(level,"Traffic"),"Ships") end
        local count=A.field(registrySource,"Count")
        if registryRows==nil or count~=registryCount or clock>=nextRegistry then
            nextRegistry=clock+0.25; registryCount=count
            local objects
            if registrySource~=nil then
                objects={}
                local n=A.field(registrySource,"Count",0)
                if type(registrySource)=="table" and rawget(registrySource,"Count")==nil then objects=registrySource
                else
                    for i=0,math.min(4096,n)-1 do local ok,v=pcall(game.get,registrySource,i); if ok and v then objects[#objects+1]=v end end
                end
            else local ok,found=pcall(game.find,"GoF2Remake.World.NpcShip"); objects=ok and found or {} end
            registryRows={}
            for _,object in ipairs(objects) do
                local a=actor(object,"npc")
                if a then registryRows[#registryRows+1]=a end
            end
        end
        return registryRows
    end
    -- PlayerCollision.Ram uses the live pool. Its maximum already includes
    -- hull upgrades and career effects that the ship definition omits.
    local function healthPools(actor)
        if not actor then return nil end
        return actor.kind=="player" and A.field(actor.health,"Hp") or A.field(actor.target,"hitpoints")
    end
    function A.baseHull(actor,snapshot)
        local value=snapshot and snapshot.maxHull or A.field(healthPools(actor),"maxHull")
        if not finite(value) or value<=0 then value=A.field(actor.target,"maxHp") end
        if not finite(value) or value<=0 then return 0 end
        return math.min(value,2147483647)
    end
    function A.baseArmor(actor,snapshot)
        local value=snapshot and snapshot.maxArmor or A.field(healthPools(actor),"maxArmor")
        if not finite(value) or value<0 then return 0 end
        return math.min(value,2147483647)
    end
    local function localBoxes(a)
        local model=a.kind=="player" and A.field(a.object,"visualModel")
            or A.field(A.field(a.object,"modelGo"),"transform")
        if model==nil then return nil end
        if a.boxModel==model and a.localBoxes~=nil then return a.localBoxes,model end
        local key
        if a.kind=="npc" then
            local scale=vec(A.field(model,"lossyScale")) or {x=1,y=1,z=1}
            key=tostring(A.field(a.spec,"ship"))..":"..tostring(A.field(model,"name"))
                ..":"..scale.x..":"..scale.y..":"..scale.z
            local shared=A.templates[key]
            if shared then a.boxModel=model; a.localBoxes=shared; a.radius=shared.radius; return shared,model end
        end
        local boxes={}
        -- Reuse the player's already-made native slice boxes. Do not force
        -- EnsureHullBoxes/Measure to rescan tens of thousands of mesh vertices.
        if a.kind=="player" and a.collision~=nil then
            for _,box in ipairs(A.list(A.field(a.collision,"hullBoxes"))) do
                local center,size=vec(A.field(box,"center")),vec(A.field(box,"size"))
                if center and size then boxes[#boxes+1]={center=center,half=mul(size,0.5)} end
                if #boxes>=8 then break end
            end
        end
        local frame=A.frame()
        if geometryFrame~=frame then geometryFrame=frame; geometryBuilds=0 end
        -- An NPC uses one model-bounds proxy. HullBounds reads mesh bounds,
        -- never their vertex arrays; cap brand-new templates to one per frame.
        if #boxes==0 then
            if a.kind=="npc" and geometryBuilds>=1 then return nil end
            local bounds=A.call("GoF2Remake.World.PlayerHull","HullBounds",model,model)
            local center,half=vec(A.field(bounds,"center")),vec(A.field(bounds,"extents"))
            if center and half and half.x>0 and half.y>0 and half.z>0 then
                boxes[1]={center=center,half=half}
                if a.kind=="npc" then geometryBuilds=geometryBuilds+1 end
            end
        end
        if #boxes==0 then
            A.warn("shape:"..tostring(a.id),"无法取得舰体分段碰撞盒；此舰保留原生行为，不用武器命中球代替舰体。")
            return nil
        end
        a.boxModel=model; a.localBoxes=boxes
        local radius=0
        local scale=vec(A.field(model,"lossyScale")) or {x=1,y=1,z=1}
        local factor=math.max(math.abs(scale.x),math.abs(scale.y),math.abs(scale.z))
        for _,box in ipairs(boxes) do
            radius=math.max(radius,(math.sqrt(dot(box.center,box.center))+math.sqrt(dot(box.half,box.half)))*factor)
        end
        boxes.radius=radius; a.radius=radius
        if key then A.templates[key]=boxes end
        return boxes,model
    end
    function A.probe(a)
        local position=A.position(a)
        if not position then return nil end
        local radius=a.radius
        if not radius then
            radius=A.field(a.target,"radius",0)
            if not finite(radius) then radius=0 end
            radius=math.max(20,radius)
        end
        return {position=position,radius=radius}
    end
    function A.pose(a)
        local boxes,model=localBoxes(a)
        if not boxes then return nil end
        local pos=A.position(a)
        local origin=vec(A.field(model,"position"))
        local scale=vec(A.field(model,"lossyScale"))
        local axes={vec(A.field(model,"right")),vec(A.field(model,"up")),vec(A.field(model,"forward"))}
        if not pos or not origin or not scale or not axes[1] or not axes[2] or not axes[3] then return nil end
        local world,scaled={},{}
        for _,box in ipairs(boxes) do
            local c={x=box.center.x*scale.x,y=box.center.y*scale.y,z=box.center.z*scale.z}
            local h={x=math.abs(box.half.x*scale.x),y=math.abs(box.half.y*scale.y),z=math.abs(box.half.z*scale.z)}
            if h.x<=0 or h.y<=0 or h.z<=0 then return nil end
            local center=add(origin,add(mul(axes[1],c.x),add(mul(axes[2],c.y),mul(axes[3],c.z))))
            world[#world+1]={center=center,half=h,axes=axes}
            scaled[#scaled+1]={center=c,half=h}
        end
        return {position=pos,shapes=world,localBoxes=scaled,baseHull=A.baseHull(a)}
    end
    function A.place(a,p)
        local vector=game.type("UnityEngine.Vector3").__new(p.x,p.y,p.z)
        game.setField(a.transform,"position",vector)
    end
    function A.sync() A.call0("UnityEngine.Physics","SyncTransforms") end
    -- Target.Damage receives a request amount, while the game applies it
    -- through shield -> armor -> hull pools (and may apply resistances,
    -- vulnerability or a damage filter).  Capture the synchronous pool
    -- delta so collision notices can distinguish requested from actual loss.
    local function poolSnapshot(target)
        if target==nil then return nil end
        local hp=A.field(target,"hitpoints")
        if hp~=nil then
            local shield=A.field(hp,"shield")
            local armor=A.field(hp,"armor")
            local hull=A.field(hp,"hull")
            if finite(shield) and finite(armor) and finite(hull) then
                return {shield=shield,armor=armor,hull=hull}
            end
        end
        return nil
    end
    local function poolDelta(before,after)
        if not before or not after then return true end
        local result={shield=math.max(0,before.shield-after.shield),
            armor=math.max(0,before.armor-after.armor),hull=math.max(0,before.hull-after.hull)}
        result.total=result.shield+result.armor+result.hull
        return result
    end
    -- Diagnostic values are captured before either damage call. Unknown data
    -- stays -1 rather than being shown as an empty shield or missing armor.
    function A.collisionSnapshot(a)
        local hp=healthPools(a)
        local result={}
        for _,key in ipairs({"shield","maxShield","armor","maxArmor","hull","maxHull"}) do
            local value=A.field(hp,key)
            result[key]=finite(value) and value>=0 and value or -1
        end
        return result
    end
    function A.damage(a,amount,byNpc,normal)
        local target=a and a.target
        if amount<1 or not A.alive(a) then
            return true
        end
        -- Weak spots or shields can forward the request to another Target.
        -- The local pool delta would then describe the wrong ship.
        local forwarded=A.field(target,"forwardTo")~=nil
        local before=not forwarded and poolSnapshot(target) or nil
        local name=byNpc and "lastNpcWeapon" or "lastPlayerWeapon"
        local previous=A.field(target,name,-1)
        local vector=game.type("UnityEngine.Vector3").__new(normal.x,normal.y,normal.z)
        -- Keep a previous weapon's damageTaken multiplier out of a physical collision.
        game.setField(target,name,-1)
        local ok,err=pcall(game.call,target,"Damage",amount,byNpc,vector)
        pcall(game.setField,target,name,previous)
        if not ok then A.warn("damage",err); error(err) end
        return poolDelta(before,poolSnapshot(target))
    end
    local impactAssets
    function A.ramImpact(a,report)
        if not a or a.kind~="npc" or type(report)~="table" or not finite(report.total) or report.total<=0 then return false end
        local layer=report.hull>0 and "hitHull" or report.armor>0 and "hitArmor" or report.shield>0 and "hitShield" or nil
        if not layer then return false end
        if impactAssets==nil then
            impactAssets=A.call0("GoF2Remake.Flight.CombatAssets","Load") or false
            if not impactAssets then A.warn("ram-impact-assets","无法读取原版战斗受击音效资源。") end
        end
        if not impactAssets then return false end
        local clips=A.field(impactAssets,layer)
        local clip=clips and A.call("GoF2Remake.Flight.CombatAssets","Pick",clips)
        local position=A.position(a)
        if not clip then A.warn("ram-impact-clip-"..layer,"原版受击音效组为空："..layer); return false end
        if not position then return false end
        local vector=game.type("UnityEngine.Vector3").__new(position.x,position.y,position.z)
        -- A modest gain compensates for this deliberately short, quiet original
        -- incoming-fire clip and helps it win the native one-shot voice pool.
        local ok,err=pcall(game.call,"GoF2Remake.Flight.Sfx","PlayAt",clip,vector,1.6)
        if not ok then A.warn("ram-impact-play-"..layer,err); return false end
        return true
    end
    function A.pushFeedback(a)
        if a.kind=="player" then A.call0(a.collision,"Hit") end
    end
    function A.obstacleTarget(obstacle)
        return A.component(obstacle,"GoF2Remake.Flight.Target")
    end
    function A.reset()
        A.actors={}; A.templates={}; A.warned={}
        level=nil; playerObject=nil; registrySource=nil; registryRows=nil; registryCount=nil
        contextFrame=nil; contextActive=nil; nextRegistry=0; geometryFrame=nil; geometryBuilds=0
    end
    function A.collect()
        for id,a in pairs(A.actors) do
            if a.kind=="npc" and (not A.alive(a) or A.field(a.object,"Gone",false)) then A.actors[id]=nil end
        end
    end
    return A
end
return M
