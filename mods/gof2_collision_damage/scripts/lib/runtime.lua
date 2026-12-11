-- One settlement per player/enemy pair. Movement snapshots precede corrections.
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function add(a,b) return {x=a.x+b.x,y=a.y+b.y,z=a.z+b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function length(a) return math.sqrt(dot(a,a)) end
local function translated(shapes,delta)
    local out={}
    for i,b in ipairs(shapes) do out[i]={center=add(b.center,delta),half=b.half,axes=b.axes} end
    return out
end
function M.new(adapter,config,geometry,balance)
    local A=adapter
    local R={adapter=A,config=config,ready=false,states={},pairs={},clock=0,generation=0,
        nativeContext=nil,statistics={contacts=0,hits=0,rotationLimits=0,teleports=0,errors=0}}
    geometry=geometry or require("lib.geometry")
    balance=balance or require("lib.balance")
    function R.active() return R.ready and A.active(R.config) end
    function R.reset(full)
        R.states={}; R.pairs={}; R.nativeContext=nil
        R.lastTick=nil
        R.generation=R.generation+1
        if full and A.reset then A.reset() end
    end
    local function guardedPlayer()
        if not R.active() then return nil end
        local p=A.player()
        if not A.playerAllowed(p) then return nil end
        return p
    end
    function R.captureBegin(kind,object)
        local player=guardedPlayer()
        if not player then return end
        local actor=kind=="player" and player or A.npc(object)
        if not actor or (kind=="player" and actor.object~=object) then return end
        if kind=="npc" and (not A.npcAllowed(actor) or not A.near(actor,player,R.config)) then return end
        local pose=A.pose(actor)
        if not pose then return end
        local frame=A.frame()
        local state=R.states[actor.id]
        if not state or state.actor.object~=object then
            state={actor=actor,firstFrame=frame}; R.states[actor.id]=state
        end
        state.frame=frame; state.before=pose; state.after=nil; state.motionAfter=nil; state.nativeCorrected=false
    end
    function R.captureEnd(kind,object)
        if not R.active() then return end
        local actor=kind=="player" and A.player() or A.npc(object)
        local state=actor and R.states[actor.id]
        if state and state.frame==A.frame() and state.actor.object==object then
            state.after=A.pose(actor); state.motionAfter=state.after
        end
    end
    function R.handlesNative(target)
        local player=guardedPlayer()
        if not player then return false end
        local p=R.states[player.id]
        if not p or p.frame~=A.frame() or not p.before or not p.after then return false end
        for _,state in pairs(R.states) do
            if state.actor.target==target and state.actor.kind=="npc" and state.frame==A.frame()
                and state.before and state.after and A.npcAllowed(state.actor) then return true end
        end
        return false
    end
    function R.suppressSmep(object)
        local p=guardedPlayer()
        if not p then return false end
        local a=A.npc(object)
        local s=a and R.states[a.id]
        if not A.pose(p) then return false end
        -- The NPC Update prefix has already verified its real hull geometry.
        return s~=nil and s.frame==A.frame() and s.before~=nil and A.npcAllowed(a)
    end
    function R.nativeUpdate(original,self)
        R.nativeContext=self
        local ok,err=pcall(original,self)
        R.nativeContext=nil
        if not ok then error(err) end
        local player=guardedPlayer()
        local state=player and R.states[player.id]
        if state and state.frame==A.frame() and state.actor.collision==self and state.after then
            local pose=A.pose(player)
            if pose then
                -- Keep native station/asteroid push-out, while retaining pre-push flight velocity.
                state.nativeCorrected=length(sub(pose.position,state.after.position))>R.config.separationSkinMeters
                state.after=pose
            end
        end
    end
    local function velocity(s,dt) return mul(sub((s.motionAfter or s.after).position,s.before.position),1/dt) end
    local function isTeleport(s,dt)
        local distance=length(sub((s.motionAfter or s.after).position,s.before.position))
        return distance>R.config.maxSweepMeters or distance/dt>R.config.teleportSpeedMps
    end
    local function mass(s)
        local overrides=R.config.massOverrides
        local spec=s.actor.spec
        local key=spec and A.field(spec,"ship") or A.field("GoF2Remake.Data.Session","ShipIndex")
        local override=type(overrides)=="table" and overrides[tostring(key)] or nil
        if finite(override) and override>0 then
            return math.max(R.config.minMass,math.min(R.config.maxMass,override))
        end
        return balance.massFromBoxes(s.after.localBoxes,R.config)
    end
    local function resolve(p,s,contact,sweeping)
        local n=contact.normal
        local pm,sm=mass(p),mass(s)
        local fraction=sm/(pm+sm)
        local startP,startS=p.after.position,s.after.position
        local movedP,movedS=startP,startS
        if sweeping and contact.t<1 and contact.t>=0 then
            -- Preserve tangential travel; only remove remaining relative penetration.
            local dp=sub(p.after.position,p.before.position)
            local ds=sub(s.after.position,s.before.position)
            local remaining=math.max(0,dot(sub(dp,ds),n)*(1-contact.t))
            movedP=add(startP,mul(n,-remaining*fraction))
            movedS=add(startS,mul(n,remaining*(1-fraction)))
        end
        p.after.shapes=translated(p.after.shapes,sub(movedP,startP))
        s.after.shapes=translated(s.after.shapes,sub(movedS,startS))
        p.after.position=movedP; s.after.position=movedS
        -- Multiple slices can touch. A bounded series of exact overlaps clears them.
        for _=1,12 do
            local hit=geometry.contact(p.after.shapes,p.after.shapes,s.after.shapes,s.after.shapes,false)
            if not hit or hit.depth<=1e-6 then break end
            local push=math.min(hit.depth+R.config.separationSkinMeters,R.config.maxCorrectionMeters)
            local dp=mul(hit.normal,-push*fraction)
            local ds=mul(hit.normal,push*(1-fraction))
            p.after.shapes=translated(p.after.shapes,dp); s.after.shapes=translated(s.after.shapes,ds)
            p.after.position=add(p.after.position,dp); s.after.position=add(s.after.position,ds)
        end
        if length(sub(p.after.position,startP))>1e-6 then A.place(p.actor,p.after.position) end
        if length(sub(s.after.position,startS))>1e-6 then A.place(s.actor,s.after.position) end
        A.sync()
    end
    local function pairKey(p,s) return tostring(p.actor.id)..":"..tostring(s.actor.id) end
    function R.tick(dt)
        if not finite(dt) or dt<=0 or dt>0.25 then R.reset(false); return end
        R.clock=R.clock+dt
        local player=guardedPlayer()
        if not player then R.reset(false); return end
        local frame=A.frame()
        local p=R.states[player.id]
        if not p or p.frame~=frame or not p.before or not p.after then return end
        if R.lastTick==frame then return end
        R.lastTick=frame
        if frame%120==0 and A.collect then A.collect() end
        local generation=R.generation
        local touched={}
        local pv=velocity(p,dt)
        local playerTeleport=isTeleport(p,dt)
        local candidates={}
        for id,s in pairs(R.states) do
            if s.actor.kind=="npc" and s.frame==frame and s.before and s.after and A.npcAllowed(s.actor) then
                local teleport=playerTeleport or isTeleport(s,dt)
                local sweeping=not teleport and not p.nativeCorrected
                local hit,reason=geometry.contact(p.before.shapes,p.after.shapes,s.before.shapes,s.after.shapes,sweeping)
                candidates[#candidates+1]={state=s,hit=hit,reason=reason,teleport=teleport,sweeping=sweeping,velocity=velocity(s,dt)}
            elseif s.frame<frame-2 then R.states[id]=nil end
        end
        -- Resolve the earliest flight contact first. A correction is never treated
        -- as a second swept flight path through other ships.
        table.sort(candidates,function(a,b)
            local at,bt=a.hit and a.hit.t or math.huge,b.hit and b.hit.t or math.huge
            if at==bt then return tostring(a.state.actor.id)<tostring(b.state.actor.id) end
            return at<bt
        end)
        local corrected=false
        for _,candidate in ipairs(candidates) do
                local s=candidate.state
                local key=pairKey(p,s)
                local pair=R.pairs[key] or {lastHit=-math.huge,latched=false,separated=R.config.releaseSeconds}
                R.pairs[key]=pair
                pair.seen=R.clock
                local teleport=candidate.teleport
                local sweeping=candidate.sweeping and not corrected
                local contact,reason=candidate.hit,candidate.reason
                if corrected then
                    contact,reason=geometry.contact(p.after.shapes,p.after.shapes,s.after.shapes,s.after.shapes,false)
                end
                if reason=="rotation_limit" then R.statistics.rotationLimits=R.statistics.rotationLimits+1 end
                if contact then
                    touched[key]=true; pair.separated=0
                    local sv=candidate.velocity
                    local v=math.max(0,dot(sub(pv,sv),contact.normal))
                    R.statistics.contacts=R.statistics.contacts+1
                    local warm=p.firstFrame==frame or s.firstFrame==frame
                    local allowed=not pair.latched and R.clock-pair.lastHit>=R.config.graceSeconds
                    -- Latch the contact before calling damage: death events can be synchronous.
                    if allowed then pair.latched=true end
                    if allowed and not warm and not teleport then
                        local dp,ds=balance.calculate(v,mass(p),mass(s),p.after.baseHull,s.after.baseHull,R.config)
                        if dp>=1 or ds>=1 then
                            pair.lastHit=R.clock; R.statistics.hits=R.statistics.hits+1
                            -- Enemy impact on itself is not credited as a player weapon kill.
                            local playerContribution=math.max(0,dot(pv,contact.normal))
                            local npcContribution=math.max(0,-dot(sv,contact.normal))
                            local enemyByNpc=npcContribution>playerContribution+1
                            if ds>=1 then A.damage(s.actor,ds,enemyByNpc,contact.normal) end
                            if R.generation~=generation then return end
                            if dp>=1 then A.damage(p.actor,dp,true,mul(contact.normal,-1)) end
                            if R.generation~=generation then return end
                            A.pushFeedback(p.actor)
                            if R.config.debug then
                                A.log(string.format("碰撞 %.1f m/s；玩家 %.1f / 敌舰 %.1f；重量 %.2f:%.2f",v,dp,ds,mass(p),mass(s)))
                            end
                        end
                    end
                    if teleport then R.statistics.teleports=R.statistics.teleports+1 end
                    -- Reconstruct contact without applying any damage to teleport travel.
                    if not A.alive or (A.alive(p.actor) and A.alive(s.actor)) then
                        resolve(p,s,contact,sweeping); corrected=true
                    end
                else
                    pair.separated=pair.separated+dt
                    if pair.separated>=R.config.releaseSeconds then pair.latched=false end
                end
        end
        for key,pair in pairs(R.pairs) do
            if pair.seen and R.clock-pair.seen>2 then R.pairs[key]=nil
            elseif not touched[key] and R.clock-pair.lastHit>10 and pair.separated>=R.config.releaseSeconds then R.pairs[key]=nil end
        end
    end
    return R
end
return M
