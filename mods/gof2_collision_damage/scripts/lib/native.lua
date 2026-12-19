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
    local priority,volumeHistory=nil,{}
    local replayCollision,replayVelocity,replayHandle
    local function removeReplayPatch()
        if not replayHandle then return end
        local ok,err=pcall(game.off,replayHandle)
        if ok then replayHandle=nil else A.warn("ram-replay-off",err) end
    end
    local sweepHandle
    A.nativeStatistics={refreshes=0,candidates=0,bufferReads=0,tests=0,prepared=0,
        volumeQueries=0,sweptContacts=0,priorityReady=false,skillSweepStops=0,
        skillRefineTests=0,skillRefinements=0,skillSweepPatchActive=false}
    local hullMask=A.field("GoF2Remake.Flight.HullCollision","HullMask",16777216)
    local ignoreTriggers=A.field("UnityEngine.QueryTriggerInteraction","Ignore",1)
    local function removeSweepPatch()
        if not sweepHandle then return true end
        local ok,err=pcall(game.off,sweepHandle)
        if not ok then A.warn("skill-sweep-off",err); return false end
        sweepHandle=nil; A.nativeStatistics.skillSweepPatchActive=false
        return true
    end
    local function installSweepPatch()
        if sweepHandle then return true end
        local ok,handle=pcall(game.patch,"GoF2Remake.Flight.PlayerCollision","SweepHulls",function(original,self)
            local lease,state=priority,activeState
            local relevant=lease and state and state.collision and A.id(state.collision)==A.id(self)
            local before=relevant and A.position(state.player)
            if relevant then lease.lastSweep=nil end
            local result=table.pack(pcall(original,self))
            if not result[1] then error(result[2]) end
            if relevant and priority==lease and activeState==state then
                local after=A.position(state.player)
                if before and after and length(sub(before,after))>0.001 then
                    lease.lastSweep={frame=A.frame(),collisionId=A.id(self),desired=before,stop=after,targetId=lease.actor.targetId}
                    A.nativeStatistics.skillSweepStops=A.nativeStatistics.skillSweepStops+1
                end
            end
            return table.unpack(result,2,result.n)
        end)
        if not ok or handle==nil then A.warn("skill-sweep-patch",handle or "原生技能扫掠接口不可用"); return false end
        sweepHandle=handle; A.nativeStatistics.skillSweepPatchActive=true
        return true
    end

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
    function A.nativePlayerVelocity(collision,actor)
        local velocity=vec((A.call0 or A.call)(collision,"Velocity"))
        if velocity then return velocity,true end
        -- Equivalent to PlayerCollision.Velocity when the private getter
        -- is unavailable. Never substitute the commanded dash speed.
        local ship=actor and actor.object or A.field(collision,"ship")
        local model=A.field(ship,"Model")
        local free=A.field(model,"FreeFlight")
        if free==true then
            local v=vec(A.field(model,"FreeVelocity"))
            local scale=A.field(ship,"metersPerUnit")
            if v and finite(scale) and scale>0 then return mul(v,scale*1000),true end
        elseif free==false then
            local forward=vec(A.field(A.field(ship,"transform"),"forward"))
            local speed=A.field(ship,"SpeedMetersPerSecond")
            if forward and finite(speed) then return mul(forward,speed),true end
        end
        return {x=0,y=0,z=0},false
    end
    function A.nativeVelocity(original,collision)
        if replayCollision==collision and replayVelocity then return clr(replayVelocity) end
        return original(collision)
    end
    function A.nativeReplayRam(original,collision,normal,velocity)
        -- Only an actual ambiguous hull Ram installs this temporary getter
        -- patch. Ordinary empty frames retain their previous bridge frequency.
        if not replayHandle then
            replayHandle=game.patch("GoF2Remake.Flight.PlayerCollision","Velocity",function(native,self)
                return A.nativeVelocity(native,self)
            end)
            if replayHandle==nil then error("原生碰撞速度回放接口不可用") end
        end
        local previousCollision,previousVelocity=replayCollision,replayVelocity
        replayCollision,replayVelocity=collision,velocity
        local result=table.pack(pcall(original,collision,normal))
        replayCollision,replayVelocity=previousCollision,previousVelocity
        if previousCollision==nil then removeReplayPatch() end
        if not result[1] then error(result[2]) end
        return table.unpack(result,2,result.n)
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
        if not finite(scripted) then scripted=-1 end
        if scripted<0 and A.field(A.field(a.object,"Hp"),"empDisabled",false) then return {x=0,y=0,z=0} end
        if A.field(a.object,"es2FlownFrame",-2)==A.frame() then
            local v=vec(A.field(a.object,"es2Vel")); if v then return mul(v,0.05) end
        end
        local observed=vec(A.field(a.object,"smepObservedVelocity"))
        if observed and length(observed)>0.01 then return mul(observed,50) end
        local speed=scripted
        if speed<0 then
            local raw=A.field(a.object,"speed")
            if not finite(raw) then return {x=0,y=0,z=0},false end
            speed=raw*A.field(A.field(a.object,"slow"),"SpeedFactor",1)
                *A.field(a.object,"roleSpeedFactor",1)*A.field(a.object,"RolePace",1)*A.field(a.object,"crewPace",1)
        end
        if speed==0 then return {x=0,y=0,z=0} end
        local forward=vec(A.field(a.transform,"forward"))
        if not forward or not finite(speed) then return {x=0,y=0,z=0},false end
        return mul(forward,speed*50)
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
    function A.nativePriority(target,clock,seconds)
        local a=actorOf(target)
        if not a or not A.position(a) then return false,"invalid-target" end
        local ttl=finite(seconds) and math.max(0.25,math.min(6,seconds)) or 3
        if priority and priority.actor.targetId==a.targetId then
            priority.actor=a; priority.expires=clock+ttl
        else
            priority={actor=a,expires=clock+ttl,ready=false}
            -- Resolve a skill target before the normal low-frequency refresh.
            -- The target is a validated local Target, not a fleet-wide search.
            nextRefresh=-math.huge
        end
        return true
    end
    function A.nativePriorityReady(target,clock)
        if not priority or priority.expires<clock or not priority.ready
            or not A.npcAllowed(priority.actor) then return false end
        if target and A.id(target)~=priority.actor.targetId then return false end
        return priority.mode==A.field("GoF2Remake.Flight.HullCollision","Mode",-1)
    end
    function A.nativeClearPriority(target)
        if priority and (target==nil or A.id(target)==priority.actor.targetId) then
            priority=nil; nextRefresh=-math.huge
            removeSweepPatch()
            A.nativeStatistics.priorityReady=false; A.nativeStatistics.priorityId=nil
        end
    end
    function A.nativeRefinePending()
        return priority~=nil and priority.lastSweep~=nil and priority.mode==0
    end
    local function forgetProxy(id,p)
        proxyIds[p.id]=nil
        A.call("UnityEngine.Object","Destroy",p.object)
        proxies[id]=nil
    end
    local function refresh(player,config,clock)
        if priority and (priority.expires<clock or not A.npcAllowed(priority.actor)) then
            A.nativeClearPriority()
        end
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
        nearList:Clear()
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
        local limit=math.max(1,math.min(4,config.maxCandidates or 4))
        if priority then
            local a=priority.actor
            local cached=proxies[a.id]
            candidates[1]={actor=a,hull=cached and cached.hull and A.nativeHull(a,true) or nil,distance=-1}
            keep[a.id]=true
        end
        for _,row in ipairs(rows) do
            if #candidates>=limit then break end
            if not keep[row.actor.id] then
                candidates[#candidates+1]=row; keep[row.actor.id]=true
            end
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
        if field=="size" or field=="localPosition" then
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
        local first=nil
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
    local function priorityCandidate(config)
        if not priority then return end
        if candidates[1] and candidates[1].actor.targetId==priority.actor.targetId then return end
        local a=priority.actor
        local cached=proxies[a.id]
        local row={actor=a,hull=cached and cached.hull and A.nativeHull(a,true) or nil,distance=-1}
        local rows={row}
        local limit=math.max(1,math.min(4,config.maxCandidates or 4))
        for _,old in ipairs(candidates) do
            if old.actor.targetId~=a.targetId and #rows<limit then rows[#rows+1]=old end
        end
        candidates=rows
        A.nativeStatistics.candidates=#candidates
    end
    local function pruneCaches()
        local keep={}
        for _,row in ipairs(candidates) do keep[row.actor.id]=true end
        for id,p in pairs(proxies) do if not keep[id] then forgetProxy(id,p) end end
        for id in pairs(volumeHistory) do if not keep[id] then volumeHistory[id]=nil end end
    end
    local function volumeSweep(state,collision,player)
        if #state.volumeCandidates==0 then return end
        local frame=A.frame()
        local current=A.position(player)
        local start=A.field(collision,"hasLastPosition",false) and vec(A.field(collision,"lastPosition")) or nil
        local step=start and current and sub(current,start)
        local playerLength=step and length(step) or 0
        local earliest=nil
        for _,row in ipairs(state.volumeCandidates) do
            local a=row.actor
            local p=A.position(a)
            local old=volumeHistory[a.id]
            local move={x=0,y=0,z=0}
            if p and old and old.frame==frame-1 and old.targetId==a.targetId then move=sub(p,old.position) end
            if p then volumeHistory[a.id]={position=p,frame=frame,targetId=a.targetId} end
            if start and current and playerLength<=300 and length(move)<=300 then
                local relative=sub(step,move)
                local distance=length(relative)
                -- Slow steps fit inside an expanded fighter volume. The extra
                -- analytic query is only needed for a potentially tunnelling
                -- step, and its count is bounded by the cached four targets.
                local minimum=math.max(3,2*(row.pad or 0))
                if distance>minimum then
                    -- Owned volume proxies may be sampled at the time of
                    -- impact without moving the real NPC. Native obstacles
                    -- use only the player's real path against their current
                    -- pose; their owners are never rewound.
                    local relativeProxy=row.proxy~=nil
                    local travel=relativeProxy and relative or step
                    local travelLength=length(travel)
                    local direction=travelLength>1e-8 and mul(travel,1/travelLength) or nil
                    local from=relativeProxy and add(start,move) or start
                    if direction then
                    A.nativeStatistics.volumeQueries=A.nativeStatistics.volumeQueries+1
                    local entry=A.call(row.obstacle,"RayDistance",clr(from),clr(direction))
                    if finite(entry) and entry>=0 and entry<travelLength then
                        local beginsInside=entry==0 and A.call(row.obstacle,"Touches",clr(from))==true
                        if not beginsInside then
                            local worldScale=math.max(math.abs(from.x),math.abs(from.y),math.abs(from.z),1)
                            local epsilon=math.min((travelLength-entry)*0.5,math.max(0.002,worldScale*1e-6))
                            local inside=add(from,mul(direction,entry+epsilon))
                            -- RayEntry only proposes a crossing. Native Touches
                            -- confirms an actual primitive overlap, then the
                            -- original C# PushOut/Ram handles it normally.
                            if A.call(row.obstacle,"Touches",clr(inside))==true then
                                local fraction=(entry+epsilon)/travelLength
                                local actual=add(start,mul(step,fraction))
                                -- MoonSharp may reuse a local slot inside this loop.
                                -- A stationary proxy must never inherit a prior offset.
                                local correction=nil
                                local applicable=true
                                if relativeProxy and length(move)>1e-8 then
                                    local transform=A.field(row.obstacle,"transform")
                                    local localPosition=vec(A.field(transform,"localPosition"))
                                    local localOffset=vec(A.call(a.transform,"InverseTransformVector",clr(mul(move,-(1-fraction)))))
                                    if localPosition and localOffset then
                                        correction={transform=transform,position=add(localPosition,localOffset)}
                                    else applicable=false end
                                end
                                if applicable and (not earliest or fraction<earliest.fraction) then
                                    earliest={position=actual,fraction=fraction,correction=correction,obstacle=row.obstacle}
                                end
                            end
                        end
                    end
                    end
                end
            end
        end
        if earliest then
            local changed=nil
            if earliest.correction then
                change(state,earliest.correction.transform,"localPosition",clr(earliest.correction.position))
                changed=#state.changes
            end
            -- Confirm the actual player path point against the temporary
            -- proxy pose. A stationary player is never dragged to the NPC's
            -- end-of-frame position merely to manufacture an overlap.
            if A.call(earliest.obstacle,"Touches",clr(earliest.position))==true then
                A.place(player,earliest.position)
                A.nativeStatistics.sweptContacts=A.nativeStatistics.sweptContacts+1
            elseif changed then
                local record=state.changes[changed]
                if same(A.field(record.object,record.field),record.written,record.field) then set(record.object,record.field,record.value) end
                table.remove(state.changes,changed)
            end
        end
    end
    function A.nativePrepare(collision,player,config,clock)
        local state={changes={},added={},volumeCandidates={},collision=collision,player=player,all=A.field("GoF2Remake.Flight.Obstacle","All")}
        if activeState then return state end
        activeState=state
        local ok,err=pcall(function()
            refresh(player,config,clock)
            if nearFailed then candidates={} end
            -- An explicit local skill target can still work when the spatial
            -- index is unavailable; it never needs a whole-fleet scan.
            priorityCandidate(config)
            pruneCaches()
            local mode=A.field("GoF2Remake.Flight.HullCollision","Mode",-1)
            if not state.all or (mode~=0 and mode~=1 and mode~=2) then return end
            A.nativeStatistics.mode=mode
            if priority and mode==0 then installSweepPatch() else removeSweepPatch() end
            if priority then priority.ready=false end
            local exactCount=0
            for _,row in ipairs(candidates) do
                local a=row.actor
                if A.npcAllowed(a) then
                    local body=A.field(a.target,"hull")
                    local nativeObstacle=A.field(body,"obstacle") or A.field(a.object,"obstacle")
                    local ready=false
                    if mode==0 and body then
                        if body and A.field(body,"obstacle")==nil then
                            local proxy=proxyFor(a,state.all)
                            change(state,body,"obstacle",proxy.obstacle)
                            exactCount=exactCount+1
                        end
                        ready=A.field(body,"Collides",false)==true
                            and A.field(A.field(body,"obstacle"),"Active",false)==true
                    else
                        -- Original/Mixed use native primitive volumes for fighters.
                        -- Existing capital obstacles retain their own hulls.
                        if nativeObstacle then
                            ready=A.field(nativeObstacle,"Active",false)==true
                            if ready and A.field(nativeObstacle,"UsesHull",false)==false then
                                state.volumeCandidates[#state.volumeCandidates+1]={actor=a,obstacle=nativeObstacle,pad=0}
                            end
                        else
                            local hull=row.hull
                            local attempted=false
                            if not hull and boundsBuilt<1 then
                                attempted=true
                                hull=A.nativeHull(a); row.hull=hull; boundsBuilt=boundsBuilt+1
                            end
                            if not hull and attempted then
                                local radius=A.field(a.target,"radius",10)
                                if finite(radius) and radius>0 then
                                    hull={center={x=0,y=0,z=0},half={x=radius,y=radius,z=radius},scale={x=1,y=1,z=1},fallback=true}
                                    row.hull=hull
                                end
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
                                    volumes:Clear()
                                    call(volumes,"Add",volume)
                                    proxy.pad=pad; proxy.volumeHull=hull
                                end
                                state.added[#state.added+1]=proxy.obstacle
                                call(state.all,"Add",proxy.obstacle)
                                state.volumeCandidates[#state.volumeCandidates+1]={actor=a,obstacle=proxy.obstacle,pad=pad,proxy=proxy}
                                ready=true
                                if mode==0 then
                                    A.warn("native-hull-missing-"..a.targetId,"敌舰缺少原生碰撞网格，已对该舰使用原生范围代理；其它舰船保持真实网格碰撞。")
                                end
                            end
                        end
                    end
                    if priority and a.targetId==priority.actor.targetId then priority.ready=ready; priority.mode=mode end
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
            volumeSweep(state,collision,player)
            A.nativeStatistics.priorityReady=priority~=nil and priority.ready or false
            A.nativeStatistics.priorityId=priority and priority.actor.targetId or nil
            A.nativeStatistics.prepared=A.nativeStatistics.prepared+1
        end)
        if not ok then pcall(A.nativeRestore,state); error(err) end
        return state
    end
    function A.nativeRefinePriority(collision,player,config,budget)
        local lease=priority
        local proof=lease and lease.lastSweep
        if not lease or not proof or not lease.ready or lease.mode~=0
            or proof.frame~=A.frame() or proof.collisionId~=A.id(collision)
            or proof.targetId~=lease.actor.targetId or not A.npcAllowed(lease.actor)
            or A.field("GoF2Remake.Flight.HullCollision","Mode",-1)~=0 then return false,0 end
        local position=A.position(player)
        if not position or length(sub(position,proof.stop))>0.0001 then return false,0 end
        local remaining=sub(proof.desired,position)
        local travel=length(remaining)
        if travel<=0.001 or travel>300 then return false,0 end
        local direction=mul(remaining,1/travel)
        local shapes=A.nativeShapes(collision)
        -- Reserve enough association budget for the real CheckHulls/Ram that
        -- follows; a low custom budget falls back to the normal native path.
        local limit=math.min(8,budget-math.min(8,#shapes))
        if limit<1 then return false,0 end
        local worldScale=math.max(math.abs(position.x),math.abs(position.y),math.abs(position.z),1)
        local backup=math.min(0.2,math.max(0.002,worldScale*1e-6))
        local skin=math.min(0.1,math.max(0.002,worldScale*1e-6))
        local tested,best=0,nil
        for _,shape in ipairs(shapes) do
            if tested>=limit then break end
            local transform=A.field(shape,"transform")
            local center=A.field(shape,"center")
            local origin=center and A.call(transform,"TransformPoint",center) or A.field(transform,"position")
            origin=vec(origin)
            local pose=vec(A.field(transform,"position"))
            local rotation=A.field(transform,"rotation")
            local scale=vec(A.field(transform,"lossyScale")) or {x=1,y=1,z=1}
            local size=vec(A.field(shape,"size"))
            local radius=not size and A.field(shape,"radius") or nil
            if origin and rotation and (size or finite(radius)) then
                local from=clr(sub(origin,mul(direction,backup)))
                local yes,hit=nil,nil
                tested=tested+1
                if size then
                    local half={x=math.abs(size.x*scale.x)*0.5,y=math.abs(size.y*scale.y)*0.5,z=math.abs(size.z*scale.z)*0.5}
                    -- BoxCast's out parameter is in the middle; explicit nil
                    -- avoids selecting the bool-only overload in game.call.
                    yes,hit=A.call("UnityEngine.Physics","BoxCast",from,clr(half),clr(direction),nil,rotation,travel+backup,hullMask,ignoreTriggers)
                else
                    radius=radius*math.max(math.abs(scale.x),math.abs(scale.y),math.abs(scale.z))
                    yes,hit=A.call("UnityEngine.Physics","SphereCast",from,radius,clr(direction),nil,travel+backup,hullMask,ignoreTriggers)
                end
                local collider=hit and A.field(hit,"collider")
                local distance=hit and A.field(hit,"distance")
                if yes and collider and finite(distance) and distance>=0 then
                    local body=A.call("GoF2Remake.Flight.HullCollision","BodyOf",collider)
                    local target=body and A.field(body,"target")
                    local wanted=target and A.id(target)==lease.actor.targetId
                    local candidate={distance=distance,wanted=wanted==true,collider=collider,shape=shape,origin=origin,pose=pose,rotation=rotation,sphere=not size}
                    if not best or distance<best.distance-0.0001
                        or math.abs(distance-best.distance)<=0.0001 and not candidate.wanted then best=candidate end
                end
            end
        end
        A.nativeStatistics.skillRefineTests=A.nativeStatistics.skillRefineTests+tested
        if not best or not best.wanted then return false,tested end
        local advance=math.min(travel+skin,math.max(0,best.distance-backup)+skin)
        if best.sphere then
            if tested>=limit or not best.pose then return false,tested end
            local transform=A.field(best.collider,"transform")
            tested=tested+1
            A.nativeStatistics.skillRefineTests=A.nativeStatistics.skillRefineTests+1
            local yes,normal,depth=A.call("UnityEngine.Physics","ComputePenetration",best.shape,clr(add(best.pose,mul(direction,advance))),best.rotation,
                best.collider,A.field(transform,"position"),A.field(transform,"rotation"))
            if not yes or not vec(normal) or not finite(depth) or depth<=0 then return false,tested end
        end
        A.place(player,add(position,mul(direction,advance)))
        A.nativeStatistics.skillRefinements=A.nativeStatistics.skillRefinements+1
        lease.lastSweep=nil
        return true,tested
    end
    function A.nativeFinishRefine(collision,player)
        local position=A.position(player)
        if position then set(collision,"lastPosition",clr(position)) end
    end
    function A.nativeObstacleActor(obstacle)
        local p=obstacle and proxyIds[A.id(obstacle)]
        if p then return A.npcAllowed(p.actor) and p.actor or nil end
        local target=A.obstacleTarget(obstacle)
        return actorOf(target)
    end
    function A.nativeRamContact(collision,player,normal,config,budget,contactDisplacement)
        if budget<=0 then return nil,0 end
        local n=vec(normal)
        if not n or length(n)<1e-6 then return nil,0 end
        n=mul(n,1/length(n))
        local displacement=vec(contactDisplacement)
        local rewind=math.max(0.002,config.contactSkinMeters or 0.12)
        if displacement then
            -- PlayerCollision calls Ram after it has already pushed the ship
            -- out of the overlapping native hull. Rewind by that measured
            -- correction to reconstruct the pose that actually penetrated.
            local correction=dot(displacement,n)
            if finite(correction) and correction>0 then
                rewind=math.max(rewind,math.min(300,correction+rewind))
            end
        end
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
        replayCollision,replayVelocity=nil,nil
        removeReplayPatch()
        if activeState then pcall(A.nativeRestore,activeState) end
        removeSweepPatch()
        for id,p in pairs(proxies) do forgetProxy(id,p) end
        proxies={}; proxyIds={}; candidates={}; nearList=nil; nearFailed=false; nextRefresh=-math.huge
        shapeCache=nil; shapeCount=nil; shapeOwner=nil; boundsCache={}
        boundsBuilt=0; priority=nil; volumeHistory={}
        A.nativeStatistics.priorityReady=false; A.nativeStatistics.priorityId=nil
    end
    return A
end
return M
