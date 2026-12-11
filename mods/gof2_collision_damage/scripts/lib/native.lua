-- Bounded native physics helpers; no Lua SAT or mesh vertex scans.
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function vec(v)
    if not v then return nil end
    local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
    if ok and finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function add(a,b) return {x=a.x+b.x,y=a.y+b.y,z=a.z+b.z} end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function length(v) return math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z) end
function M.attach(A,game)
    local Vector=game.type("UnityEngine.Vector3")
    local function clr(v) return Vector.__new(v.x,v.y,v.z) end
    local shapeCache,shapeCount,shapeOwner
    local nearList,nearFailed,proxyObject,proxyBox
    local nativeBounds,boundsFrame,boundsBuilt={},nil,0
    function A.nativeHull(a,onlyCached)
        local model=a.kind=="player" and A.field(a.object,"visualModel")
            or A.field(A.field(a.object,"modelGo"),"transform")
        if not model then return nil end
        local id=A.id(model)
        local scale=vec(A.field(a.transform,"lossyScale")) or {x=1,y=1,z=1}
        local modelScale=vec(A.field(model,"lossyScale")) or scale
        local key=tostring(a.spec and A.field(a.spec,"ship") or A.field("GoF2Remake.Data.Session","ShipIndex"))
            ..":"..tostring(A.field(model,"name"))..":"..modelScale.x..":"..modelScale.y..":"..modelScale.z
        if a.nativeHullModel==id and a.nativeHullKey==key and a.nativeHullBounds then return a.nativeHullBounds end
        if nativeBounds[key] then a.nativeHullModel=id; a.nativeHullKey=key; a.nativeHullBounds=nativeBounds[key]; return nativeBounds[key] end
        if onlyCached then return nil end
        local bounds=A.call("GoF2Remake.World.PlayerHull","HullBounds",a.transform,model)
        local center,half=vec(A.field(bounds,"center")),vec(A.field(bounds,"extents"))
        if not center or not half or half.x<=0 or half.y<=0 or half.z<=0 then return nil end
        half={x=math.abs(half.x*scale.x),y=math.abs(half.y*scale.y),z=math.abs(half.z*scale.z)}
        a.nativeHullModel=id; a.nativeHullKey=key; a.nativeHullBounds={center=center,half=half}
        nativeBounds[key]=a.nativeHullBounds
        return a.nativeHullBounds
    end
    function A.nativeMass(a,config)
        local hull=A.nativeHull(a)
        if not hull then return 1 end
        local h=hull.half
        local logWeight=(math.log(h.x*2)+math.log(h.y*2)+math.log(h.z*2))/3-math.log(config.referenceSize)
        return math.max(config.minMass,math.min(config.maxMass,math.exp(logWeight)))
    end
    local function component(o,t) local ok,v=pcall(game.component,o,t); return ok and v or nil end
    function A.nativePlayerVelocity(collision)
        return vec(A.call(collision,"Velocity")) or {x=0,y=0,z=0}
    end
    function A.nativeNpcVelocity(a)
        if A.field(a.object,"Asleep",false) or A.field(a.object,"parked",false)
            or A.field(a.object,"frozen",false) then return {x=0,y=0,z=0} end
        local scripted=A.field(a.object,"scriptedSpeed",-1)
        if scripted<0 and A.field(A.field(a.object,"Hp"),"empDisabled",false) then return {x=0,y=0,z=0} end
        local frame=A.frame()
        if A.field(a.object,"es2FlownFrame",-2)==frame then
            local v=vec(A.field(a.object,"es2Vel")); if v then return mul(v,0.05) end
        end
        local observed=vec(A.field(a.object,"smepObservedVelocity"))
        if observed and length(observed)>0.01 then return mul(observed,50) end
        local speed=scripted
        if not finite(speed) or speed<0 then
            speed=A.field(a.object,"speed",0)*A.field(A.field(a.object,"slow"),"SpeedFactor",1)
                *A.field(a.object,"roleSpeedFactor",1)*A.field(a.object,"RolePace",1)*A.field(a.object,"crewPace",1)
        end
        local forward=vec(A.field(a.transform,"forward"))
        return forward and finite(speed) and mul(forward,speed*50) or {x=0,y=0,z=0}
    end
    function A.nativeShapes(collision)
        local count=A.field(collision,"SmepShapeCount",0)
        local owner=A.id(collision)
        if shapeCache and shapeCount==count and shapeOwner==owner and A.field(shapeCache[1],"enabled",false) then return shapeCache end
        local shapes={}
        for i=0,math.min(8,count)-1 do
            local shape=A.call(collision,"SmepShapeAt",i)
            if shape and A.field(shape,"enabled",false) then shapes[#shapes+1]=shape end
        end
        shapeOwner=owner; shapeCount=count; shapeCache=shapes
        return shapes
    end
    local function descriptor(shape)
        local t=A.field(shape,"transform")
        local position,rotation=A.field(t,"position"),A.field(t,"rotation")
        if not position or not rotation then return nil end
        local center=A.field(shape,"center")
        local world=center and A.call(t,"TransformPoint",center) or position
        local size=vec(A.field(shape,"size"))
        local scale=vec(A.field(t,"lossyScale")) or {x=1,y=1,z=1}
        local half=size and {x=math.abs(size.x*scale.x)*0.5,y=math.abs(size.y*scale.y)*0.5,z=math.abs(size.z*scale.z)*0.5}
        local radius=A.field(shape,"radius")
        if finite(radius) then radius=radius*math.max(math.abs(scale.x),math.abs(scale.y),math.abs(scale.z)) end
        return {shape=shape,position=position,rotation=rotation,center=world,half=half,radius=radius}
    end
    local function targetOf(collider)
        local body=A.call("GoF2Remake.Flight.HullCollision","BodyOf",collider)
        if not body or A.field(body,"obstacle")~=nil then return nil end
        if A.call("GoF2Remake.Flight.HullCollision","Shown",collider)==false then return nil end
        local target=A.field(body,"target")
        local npc=target and component(target,"GoF2Remake.World.NpcShip")
        local a=npc and A.npc(npc)
        return a and A.npcAllowed(a) and a or nil
    end
    local function penetration(d,collider,position)
        local t=A.field(collider,"transform")
        local yes,normal,depth=A.call("UnityEngine.Physics","ComputePenetration",d.shape,d.position,d.rotation,
            collider,position or A.field(t,"position"),A.field(t,"rotation"))
        normal=vec(normal)
        if yes and normal and finite(depth) and depth>0 then return normal,depth end
    end
    function A.nativeSupplement(collision,player,startPosition,config)
        -- Kept as a stable no-op entry: all collection now happens directly
        -- after the original bounded overlap/sweep methods, never by All calls.
        A.lastNativeTests=0; A.lastNativeQueries=0
        return {}
    end
    function A.nativeOverlap(collision,player,shape,config,budget)
        local d=descriptor(shape)
        local result,seen={},{}
        if not d or budget<=0 then return result,0 end
        local colliders=A.field("GoF2Remake.Flight.PlayerCollision","overlaps")
        if type(colliders)~="table" then return result,0 end
        local tested=0
        -- The original OverlapNonAlloc buffer has exactly 32 slots. Tail slots
        -- may be stale; an explicit native penetration recheck rejects them.
        for i=1,32 do
            local collider=colliders[i]
            if collider then
                local a=targetOf(collider)
                if a and not seen[a.id] then
                    tested=tested+1
                    local normal,depth=penetration(d,collider)
                    if normal then
                        seen[a.id]=true
                        result[#result+1]={actor=a,normal=normal,depth=depth,t=1,shape=d,collider=collider}
                    end
                end
            end
            if tested>=budget or #result>=config.maxCandidates then break end
        end
        return result,tested
    end
    function A.nativeSweep(collision,player,startPosition,config,budget)
        local result,seen={},{}
        if not startPosition or budget<=0 then return result,0 end
        local position=A.position(player)
        if not position then return result,0 end
        local step=sub(position,startPosition); local distance=length(step)
        if distance<=0.01 or distance>math.min(300,config.maxSweepMeters)
            or A.field("GoF2Remake.Flight.HullCollision","Any",false)==false then return result,0 end
        local probe=A.field(collision,"probe")
        local d=probe and descriptor(probe)
        if not d then return result,0 end
        if finite(d.radius) and distance<d.radius*0.5 then return result,0 end
        local hits=A.field("GoF2Remake.Flight.HullCollision","hits")
        if type(hits)~="table" then return result,0 end
        local realShapes={}
        for _,shape in ipairs(A.nativeShapes(collision)) do
            local real=descriptor(shape); if real then realShapes[#realShapes+1]=real end
        end
        local tested=0
        for i=1,64 do
            local entry=hits[i]
            local collider=entry and A.field(entry,"collider")
            local at=entry and A.field(entry,"distance")
            if collider and finite(at) and at>=0 and at<=distance then
                local a=targetOf(collider)
                if a and not seen[a.id] then
                    local rootAt=add(startPosition,mul(step,at/distance))
                    -- Validate stale slots against the real native hull boxes,
                    -- not merely the larger broad-phase probe sphere.
                    for _,real in ipairs(realShapes) do
                        if tested>=budget then break end
                        local poseAt=add(vec(real.position),sub(rootAt,position))
                        local moved={shape=real.shape,position=clr(poseAt),rotation=real.rotation}
                        tested=tested+1
                        local normal,depth=penetration(moved,collider)
                        if normal then
                            seen[a.id]=true
                            result[#result+1]={actor=a,normal=normal,depth=depth,t=at/distance,
                                stop=add(rootAt,mul(normal,depth+config.separationSkinMeters))}
                            break
                        end
                    end
                end
            end
            if tested>=budget or #result>=config.maxCandidates then break end
        end
        table.sort(result,function(a,b) return a.t<b.t end)
        return result,tested
    end
    function A.nativeRecheck(contact)
        if contact.proxyPosition then
            game.setField(proxyBox,"size",clr(mul(contact.proxyHalf,2)))
            local d=descriptor(contact.shape.shape)
            if not d then return nil end
            local yes,normal,depth=A.call("UnityEngine.Physics","ComputePenetration",d.shape,d.position,d.rotation,
                proxyBox,contact.proxyPosition,contact.proxyRotation)
            normal=vec(normal)
            return yes and normal or nil,finite(depth) and depth or nil
        end
        if contact.collider then
            local d=descriptor(contact.shape.shape); if not d then return nil end
            return penetration(d,contact.collider)
        end
        return contact.normal,contact.depth
    end
    function A.nativeApply(player,collision,contact,normal,depth)
        local position=A.position(player); if not position then return end
        if contact.stop then position=contact.stop
        elseif normal and depth and depth>0 then position=add(position,mul(normal,depth+0.002))
        else return end
        A.place(player,position); game.setField(collision,"lastPosition",clr(position))
    end
    function A.nativeSmepContact(collision,npc,before,after,budget)
        local a=A.npc(npc); if not a or not A.npcAllowed(a) then return nil end
        local colliders=A.list(A.field(A.field(a.target,"hull"),"colliders"))
        local change=sub(after,before); local len=length(change); if len<0.001 then return nil end
        local back=mul(change,-1/len)
        local tested=0
        for _,shape in ipairs(A.nativeShapes(collision)) do
            local d=descriptor(shape)
            if d then for _,collider in ipairs(colliders) do
                local p=vec(A.field(A.field(collider,"transform"),"position"))
                if p then for _,skin in ipairs({0,0.16,0.5,1}) do
                    if tested>=math.min(16,budget or 16) then return nil,nil,tested end
                    tested=tested+1
                    local normal=penetration(d,collider,clr(add(p,mul(back,skin))))
                    if normal then return a,normal,tested end
                end end
            end end
        end
        return nil,nil,tested
    end
    -- Original collision mode has no native mesh buffers. Use the engine's
    -- existing spatial index and a single reusable primitive collider instead
    -- of scanning or adding obstacles to the fleet. This is a bounds proxy.
    function A.nativeOriginal(collision,player,startPosition,config,budget)
        local result={}
        if budget<=0 or A.field("GoF2Remake.Flight.HullCollision","Mode",-1)~=2 or nearFailed then return result,0 end
        if nearList==nil then
            local spheres=A.call("GoF2Remake.Flight.TargetGrid","Spheres",A.frame())
            nearList=spheres and A.call(spheres,"GetRange",0,0)
            if nearList==nil or nearList==spheres then
                nearFailed=true
                nearList=nil
                A.warn("original-index","原版碰撞模式的近域索引不可用；保留原生货船碰撞，普通战机请使用混合或精确碰撞模式。")
                return result,0
            end
        end
        local shapes=A.nativeShapes(collision)
        local d=shapes[1] and descriptor(shapes[1])
        if not d then return result,0 end
        A.call(nearList,"Clear")
        local center=vec(d.center); if not center then return result,0 end
        local queried={}
        local function near(point)
            local key=""
            for _,size in ipairs({250,2500}) do
                key=key..math.floor(point.x/size)..","..math.floor(point.y/size)..","..math.floor(point.z/size)..":"
            end
            if not queried[key] then
                queried[key]=true
                A.call("GoF2Remake.Flight.TargetGrid","Near",clr(point),A.frame(),nearList)
            end
        end
        near(center)
        local r=finite(d.radius) and d.radius or 20
        for _,x in ipairs({-r,r}) do for _,y in ipairs({-r,r}) do for _,z in ipairs({-r,r}) do
            near(add(center,{x=x,y=y,z=z}))
        end end end
        local seen,candidates={},{}
        local count=A.field(nearList,"Count",0)
        if count>1024 then
            A.call(nearList,"RemoveRange",1024,count-1024)
            if A.field(nearList,"Count",count)>1024 then
                A.warn("original-cap","无法限制原版近域索引读取量；保留原生货船碰撞，普通战机请使用混合或精确碰撞模式。")
                nearFailed=true; return result,0
            end
        end
        local ok,targets=pcall(game.table,nearList)
        if not ok or type(targets)~="table" then
            A.warn("original-copy","无法读取原版近域索引；保留原生货船碰撞，普通战机请使用混合或精确碰撞模式。")
            nearFailed=true; return result,0
        end
        for i=1,math.min(1024,#targets) do
            local target=targets[i]
            if target then
                local id=A.id(target)
                if not seen[id] then
                    seen[id]=true
                    if A.field(target,"isShip",false) and not A.field(target,"isPlayer",false)
                        and A.field(target,"hostileToPlayer",false) then
                    local npc=component(target,"GoF2Remake.World.NpcShip")
                    local actor=npc and A.npc(npc)
                    if actor and A.npcAllowed(actor) and A.field(actor.object,"obstacle")==nil then
                        local position=A.position(actor)
                        if position then candidates[#candidates+1]={actor=actor,distance=length(sub(position,center))} end
                    end
                    end
                end
            end
        end
        table.sort(candidates,function(a,b) return a.distance<b.distance end)
        if #candidates==0 then return result,0 end
        if proxyBox==nil then
            proxyObject=game.type("UnityEngine.GameObject").__new("GoF2CollisionBoundsProxy")
            game.setField(proxyObject,"layer",23)
            game.setField(A.field(proxyObject,"transform"),"position",clr({x=1000000,y=1000000,z=1000000}))
            proxyBox=game.addComponent(proxyObject,"UnityEngine.BoxCollider")
            game.setField(proxyBox,"isTrigger",true)
        end
        local frame=A.frame()
        if boundsFrame~=frame then boundsFrame=frame; boundsBuilt=0 end
        local tested=0
        local current=A.position(player)
        for i=1,math.min(config.maxCandidates,#candidates) do
            local a=candidates[i].actor
            local hull=A.nativeHull(a,true)
            if not hull and boundsBuilt<1 then hull=A.nativeHull(a); boundsBuilt=boundsBuilt+1 end
            if hull then
                local position=A.call(a.transform,"TransformPoint",clr(hull.center))
                local rotation=A.field(a.transform,"rotation")
                if position and rotation then
                    game.setField(proxyBox,"size",clr(mul(hull.half,2)))
                    tested=tested+1
                    local yes,normal,depth=A.call("UnityEngine.Physics","ComputePenetration",d.shape,d.position,d.rotation,
                        proxyBox,position,rotation)
                    normal=vec(normal)
                    if yes and normal and finite(depth) and depth>0 then
                        result[#result+1]={actor=a,normal=normal,depth=depth,t=1,shape=d,
                            proxyPosition=position,proxyRotation=rotation,proxyHalf=hull.half}
                    elseif startPosition and current and tested<budget then
                        local npcMove=mul(A.nativeNpcVelocity(a),math.max(0,A.dt()))
                        local relative=sub(sub(current,startPosition),npcMove)
                        local len=length(relative)
                        if len>0.01 and len<=config.maxSweepMeters then
                            local from=A.call(a.transform,"InverseTransformPoint",clr(add(startPosition,npcMove)))
                            local dir=A.call(a.transform,"InverseTransformDirection",clr(mul(relative,1/len)))
                            local half=add(hull.half,{x=r,y=r,z=r})
                            local entry=from and dir and A.call("GoF2Remake.Flight.CollisionVolume","BoxEntry",from,dir,clr(hull.center),clr(half))
                            if finite(entry) and entry>=0 and entry<=len then
                                local t=math.min(1,(entry+0.002)/len)
                                local rootAt=add(startPosition,mul(sub(current,startPosition),t))
                                local pAt=add(vec(d.position),sub(rootAt,current))
                                local nAt=sub(vec(position),mul(npcMove,1-t))
                                tested=tested+1
                                yes,normal,depth=A.call("UnityEngine.Physics","ComputePenetration",d.shape,clr(pAt),d.rotation,
                                    proxyBox,clr(nAt),rotation)
                                normal=vec(normal)
                                if yes and normal and finite(depth) and depth>0 then
                                    result[#result+1]={actor=a,normal=normal,depth=depth,t=t,
                                        stop=add(rootAt,mul(normal,depth+config.separationSkinMeters))}
                                end
                            end
                        end
                    end
                end
            end
            if tested>=budget or #result>=config.maxCandidates then break end
        end
        table.sort(result,function(a,b) return a.t<b.t end)
        return result,tested
    end
    function A.nativeReset()
        shapeCache=nil; shapeCount=nil; shapeOwner=nil; nearList=nil; nearFailed=false
        nativeBounds={}; boundsFrame=nil; boundsBuilt=0
        if proxyObject then A.call("UnityEngine.Object","Destroy",proxyObject) end
        proxyObject=nil; proxyBox=nil
    end
    return A
end
return M
