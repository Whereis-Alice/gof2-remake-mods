-- Native collision preparation, scoped to the player's C# Update.
-- No per-NPC patch, per-shape Lua query, SAT or mesh-vertex traversal.
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function vec(v)
    if not v then return nil end
    local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
    return ok and finite(x) and finite(y) and finite(z) and {x=x,y=y,z=z} or nil
end
local function add(a,b) return {x=a.x+b.x,y=a.y+b.y,z=a.z+b.z} end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function length(a) return math.sqrt(dot(a,a)) end
function M.attach(A,game)
    local Vector=game.type("UnityEngine.Vector3")
    local function clr(v) return Vector.__new(v.x,v.y,v.z) end
    local function call(o,m,...) return game.call(o,m,...) end
    local function set(o,k,v) game.setField(o,k,v) end
    local shapeCache,shapeCount,shapeOwner
    local boundsCache,proxies,proxyIds,candidates={},{},{},{}
    local nearList,nearFailed,nextRefresh=nil,false,-math.huge
    local activeState,boundsBuilt=nil,0
    A.nativeStatistics={refreshes=0,candidates=0,bufferReads=0,tests=0,prepared=0}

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
        local hull=boundsCache[key]
        if not hull then
            if onlyCached then return nil end
            local bounds=A.call("GoF2Remake.World.PlayerHull","HullBounds",a.transform,model)
            local center,half=vec(A.field(bounds,"center")),vec(A.field(bounds,"extents"))
            if not center or not half or half.x<=0 or half.y<=0 or half.z<=0 then return nil end
            hull={center=center,half={x=math.abs(half.x*scale.x),y=math.abs(half.y*scale.y),z=math.abs(half.z*scale.z)},scale=scale}
            boundsCache[key]=hull
        end
        a.nativeHullModel=id; a.nativeHullKey=key; a.nativeHullBounds=hull
        return hull
    end
    function A.nativeMass(a,config)
        local hull=A.nativeHull(a)
        if not hull then return 1 end
        local h=hull.half
        local w=(math.log(h.x*2)+math.log(h.y*2)+math.log(h.z*2))/3-math.log(config.referenceSize)
        return math.max(config.minMass,math.min(config.maxMass,math.exp(w)))
    end
    function A.nativePlayerVelocity(collision)
        return vec(A.call(collision,"Velocity")) or {x=0,y=0,z=0}
    end
    function A.nativeGrace(collision,seconds)
        local old=A.field(collision,"graceLeft",0)
        if not finite(old) then old=0 end
        set(collision,"graceLeft",math.max(old,seconds))
    end
    function A.nativeNpcVelocity(a)
        if A.field(a.object,"Asleep",false) or A.field(a.object,"parked",false)
            or A.field(a.object,"frozen",false) then return {x=0,y=0,z=0} end
        local scripted=A.field(a.object,"scriptedSpeed",-1)
        if scripted<0 and A.field(A.field(a.object,"Hp"),"empDisabled",false) then return {x=0,y=0,z=0} end
        if A.field(a.object,"es2FlownFrame",-2)==A.frame() then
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
    local function actorOf(target)
        local object=target and A.component(target,"GoF2Remake.World.NpcShip")
        local a=object and A.npc(object)
        return a and A.npcAllowed(a) and a or nil
    end
    local function forgetProxy(id,p)
        proxyIds[p.id]=nil
        A.call("UnityEngine.Object","Destroy",p.object)
        proxies[id]=nil
    end
    local function refresh(player,config,clock)
        if nearFailed or clock<nextRefresh then return end
        nextRefresh=clock+(config.refreshSeconds or 0.25)
        boundsBuilt=0
        A.nativeStatistics.refreshes=A.nativeStatistics.refreshes+1
        local frame=A.frame()
        if nearList==nil then
            local shared=A.call("GoF2Remake.Flight.TargetGrid","Spheres",frame)
            nearList=shared and A.call(shared,"GetRange",0,0)
            if nearList==nil or nearList==shared then
                nearFailed=true; nearList=nil
                A.warn("native-index","原生近域索引不可用；保留原生碰撞，不启动全舰队扫描。")
                return
            end
        end
        local center=A.position(player)
        if not center then return end
        call(nearList,"Clear")
        -- Native cells cover the immediate contact zone and one approach cell.
        -- Broad spheres automatically add large hulls to the returned lists.
        local cells={}
        for _,x in ipairs({0,-250,250}) do for _,y in ipairs({0,-250,250}) do for _,z in ipairs({0,-250,250}) do
            local point=add(center,{x=x,y=y,z=z})
            local key=""
            for _,size in ipairs({250,2500}) do
                key=key..math.floor(point.x/size)..","..math.floor(point.y/size)..","..math.floor(point.z/size)..":"
            end
            if not cells[key] then
                cells[key]=true
                call("GoF2Remake.Flight.TargetGrid","Near",clr(point),frame,nearList)
            end
        end end end
        local count=A.field(nearList,"Count",0)
        if count>1024 then
            call(nearList,"RemoveRange",1024,count-1024)
            if A.field(nearList,"Count",count)>1024 then
                nearFailed=true; candidates={}
                A.warn("native-index-cap","近域索引无法有界读取；保留原生碰撞。")
                return
            end
        end
        local ok,targets=pcall(game.table,nearList)
        if not ok or type(targets)~="table" then
            nearFailed=true; candidates={}
            A.warn("native-index-copy","近域索引转换失败；保留原生碰撞。")
            return
        end
        local seen,rows={},{}
        for i=1,math.min(1024,#targets) do
            local target=targets[i]
            local id=target and A.id(target)
            if id and not seen[id] then
                seen[id]=true
                if A.field(target,"isShip",false) and not A.field(target,"isPlayer",false)
                    and A.field(target,"hostileToPlayer",false) then
                    local a=actorOf(target)
                    local p=a and A.position(a)
                    if p then
                        local proxy=proxies[a.id]
                        local hull=proxy and proxy.hull and A.nativeHull(a,true) or nil
                        rows[#rows+1]={actor=a,hull=hull,distance=dot(sub(p,center),sub(p,center))}
                    end
                end
            end
        end
        table.sort(rows,function(a,b) return a.distance<b.distance end)
        local keep={}
        candidates={}
        for i=1,math.min(config.maxCandidates or 4,#rows) do
            candidates[i]=rows[i]; keep[rows[i].actor.id]=true
        end
        for id,p in pairs(proxies) do if not keep[id] then forgetProxy(id,p) end end
        A.nativeStatistics.candidates=#candidates
    end
    local function proxyFor(a,all)
        local old=proxies[a.id]
        if old and old.actor.targetId==a.targetId then return old end
        if old then forgetProxy(a.id,old) end
        local object=game.type("UnityEngine.GameObject").__new("GoF2CollisionContact")
        local proxy
        local ok,err=pcall(function()
            local transform=A.field(object,"transform")
            call(transform,"SetParent",a.transform,false)
            proxy=game.addComponent(object,"GoF2Remake.Flight.Obstacle")
            if not proxy then error("原生 Obstacle 创建失败") end
            -- OnEnable registered it. Keep it enabled, but out of avoidance.
            call(all,"Remove",proxy)
            set(proxy,"landmark",false); set(proxy,"isStation",false)
            set(proxy,"rotates",true)
            local volume=call("GoF2Remake.Flight.CollisionVolume","Sphere",clr({x=0,y=0,z=0}),0.001)
            call(A.field(proxy,"volumes"),"Add",volume)
        end)
        if not ok then
            if proxy then pcall(call,all,"Remove",proxy) end
            A.call("UnityEngine.Object","Destroy",object)
            error(err)
        end
        local p={actor=a,object=object,obstacle=proxy,id=A.id(proxy)}
        proxies[a.id]=p; proxyIds[p.id]=p
        return p
    end
    local function change(state,object,field,value)
        local old=A.field(object,field)
        local record={object=object,field=field,value=old,written=value}
        state.changes[#state.changes+1]=record
        set(object,field,value)
        -- Read the real CLR value after coercion (including float32 vectors).
        record.written=A.field(object,field,value)
    end
    local function same(value,written,field)
        if field=="size" then
            -- Unity Vector3 == is approximate. Ownership requires exact
            -- float components, including a tiny change from another mod.
            local a,b=vec(value),vec(written)
            return a and b and a.x==b.x and a.y==b.y and a.z==b.z
        end
        if value==written then return true end
        if value==nil or written==nil then return false end
        -- Do not probe x/y/z on Unity objects: missing member exceptions are
        -- precisely the kind of per-frame bridge work this version removes.
        return A.id(value)==A.id(written)
    end
    function A.nativeRestore(state)
        if not state or state.restored then return end
        local first
        for i=#state.added,1,-1 do
            local ok,err=pcall(call,state.all,"Remove",state.added[i])
            if not ok and not first then first=err end
        end
        for i=#state.changes,1,-1 do
            local c=state.changes[i]
            local ok,err=pcall(function()
                -- A synchronous native/other-mod callback may have replaced
                -- this field. Restore only while it is still our own value.
                if same(A.field(c.object,c.field),c.written,c.field) then set(c.object,c.field,c.value) end
            end)
            if not ok and not first then first=err end
        end
        if first then error(first) end
        state.restored=true
        if activeState==state then activeState=nil end
    end
    function A.nativePrepare(collision,player,config,clock)
        local state={changes={},added={},all=A.field("GoF2Remake.Flight.Obstacle","All")}
        if activeState then return state end
        activeState=state
        local ok,err=pcall(function()
            refresh(player,config,clock)
            local mode=A.field("GoF2Remake.Flight.HullCollision","Mode",-1)
            if not state.all or (mode~=0 and mode~=1 and mode~=2) then return end
            local exactCount=0
            for _,row in ipairs(candidates) do
                local a=row.actor
                if A.npcAllowed(a) then
                    if mode==0 then
                        local body=A.field(a.target,"hull")
                        if body and A.field(body,"obstacle")==nil then
                            local proxy=proxyFor(a,state.all)
                            change(state,body,"obstacle",proxy.obstacle)
                            exactCount=exactCount+1
                        end
                    else
                        -- Original/Mixed use native primitive volumes for fighters.
                        -- Existing capital obstacles retain their own hulls.
                        local body=A.field(a.target,"hull")
                        if A.field(a.object,"obstacle")==nil and A.field(body,"obstacle")==nil then
                            local hull=row.hull
                            if not hull and boundsBuilt<1 then
                                hull=A.nativeHull(a); row.hull=hull; boundsBuilt=boundsBuilt+1
                            end
                            if hull then
                                local proxy=proxyFor(a,state.all)
                                proxy.hull=hull
                                local radius=A.field(A.field(collision,"probe"),"radius",3)
                                local pad=math.max(0,radius)+(config.contactSkinMeters or 0.12)
                                local scale=hull.scale or {x=1,y=1,z=1}
                                local center={x=hull.center.x*scale.x,y=hull.center.y*scale.y,z=hull.center.z*scale.z}
                                if proxy.pad~=pad or proxy.volumeHull~=hull then
                                    local volume=call("GoF2Remake.Flight.CollisionVolume","Box",clr(center),clr(add(hull.half,{x=pad,y=pad,z=pad})))
                                    local volumes=A.field(proxy.obstacle,"volumes")
                                    call(volumes,"Clear"); call(volumes,"Add",volume)
                                    proxy.pad=pad; proxy.volumeHull=hull
                                end
                                state.added[#state.added+1]=proxy.obstacle
                                call(state.all,"Add",proxy.obstacle)
                            end
                        end
                    end
                end
            end
            -- SMEP leaves 0.08 m after separation. A temporary skin on existing
            -- native boxes lets the player's own C# pass observe tiny contacts.
            -- The probe/hit sphere for weapons is never enlarged.
            local skin=config.contactSkinMeters or 0.12
            if exactCount>0 and skin>0 then
                for _,shape in ipairs(A.nativeShapes(collision)) do
                    local size=A.field(shape,"size")
                    local v=vec(size)
                    if v then
                        local scale=vec(A.field(A.field(shape,"transform"),"lossyScale")) or {x=1,y=1,z=1}
                        local expanded={x=v.x+2*skin/math.max(0.001,math.abs(scale.x)),y=v.y+2*skin/math.max(0.001,math.abs(scale.y)),z=v.z+2*skin/math.max(0.001,math.abs(scale.z))}
                        change(state,shape,"size",clr(expanded))
                        -- change() read back the real float32 CLR struct.
                    end
                end
            end
            A.nativeStatistics.prepared=A.nativeStatistics.prepared+1
        end)
        if not ok then pcall(A.nativeRestore,state); error(err) end
        return state
    end
    function A.nativeObstacleActor(obstacle)
        local p=obstacle and proxyIds[A.id(obstacle)]
        if p then return A.npcAllowed(p.actor) and p.actor or nil end
        local target=A.obstacleTarget(obstacle)
        return actorOf(target)
    end
    function A.nativeRamContact(collision,player,normal,config,budget)
        if budget<=0 then return nil,0 end
        local n=vec(normal)
        if not n or length(n)<1e-6 then return nil,0 end
        n=mul(n,1/length(n))
        -- Runtime calls this only for an actual Ram inside CheckHulls.
        local overlaps=A.field("GoF2Remake.Flight.PlayerCollision","overlaps")
        A.nativeStatistics.bufferReads=A.nativeStatistics.bufferReads+1
        if type(overlaps)~="table" then return nil,0 end
        local shapes=A.nativeShapes(collision)
        local seen,tested={},0
        for i=1,32 do
            local collider=overlaps[i]
            local id=collider and A.id(collider)
            if id and not seen[id] then
                seen[id]=true
                local body=A.call("GoF2Remake.Flight.HullCollision","BodyOf",collider)
                local target=body and A.field(body,"target")
                local obstacle=body and A.field(body,"obstacle")
                if target and obstacle and A.field(obstacle,"Active",false)==true
                    and A.field(body,"Collides",false)==true and A.field(obstacle,"landmark",false)==false
                    and A.call("GoF2Remake.Flight.HullCollision","Shown",collider)~=false then
                    local a=actorOf(target)
                    if a then
                        for _,shape in ipairs(shapes) do
                            if tested>=budget then
                                A.nativeStatistics.tests=A.nativeStatistics.tests+tested
                                return nil,tested
                            end
                            local t=A.field(shape,"transform")
                            local p=vec(A.field(t,"position"))
                            if p then
                                local rewind=math.max(0.002,config.contactSkinMeters or 0.12)
                                local ct=A.field(collider,"transform")
                                tested=tested+1
                                local yes,dir,depth=A.call("UnityEngine.Physics","ComputePenetration",shape,clr(sub(p,mul(n,rewind))),A.field(t,"rotation"),
                                    collider,A.field(ct,"position"),A.field(ct,"rotation"))
                                dir=vec(dir)
                                if yes and dir and finite(depth) and depth>0 and length(dir)>1e-6
                                    and dot(mul(dir,1/length(dir)),n)>0.8 then
                                    A.nativeStatistics.tests=A.nativeStatistics.tests+tested
                                    return a,tested
                                end
                            end
                        end
                    end
                end
            end
        end
        A.nativeStatistics.tests=A.nativeStatistics.tests+tested
        return nil,tested
    end
    function A.nativeReset()
        if activeState then pcall(A.nativeRestore,activeState) end
        for id,p in pairs(proxies) do forgetProxy(id,p) end
        proxies={}; proxyIds={}; candidates={}; nearList=nil; nearFailed=false; nextRefresh=-math.huge
        shapeCache=nil; shapeCount=nil; shapeOwner=nil; boundsCache={}
        boundsBuilt=0
    end
    return A
end
return M
