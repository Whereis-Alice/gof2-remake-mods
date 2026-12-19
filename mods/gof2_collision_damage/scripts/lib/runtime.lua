-- Damage only after native C# reports a contact. No NPC or geometry loop.
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function length(a) return math.sqrt(dot(a,a)) end
local function vec(v)
    if not v then return nil end
    local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
    return ok and finite(x) and finite(y) and finite(z) and {x=x,y=y,z=z} or nil
end
function M.new(A,config,unused,balance)
    balance=balance or require("lib.balance")
    local R={adapter=A,config=config,ready=false,clock=0,generation=0,pairs={},frame=nil,
        nativeContext=nil,path=nil,target=nil,hullContactAnchor=nil,
        statistics={frames=0,contacts=0,hits=0,errors=0,nativeTests=0,bufferReads=0,volumeQueries=0,rams=0,skillTests=0,teleports=0,unmatchedHullRams=0}}
    local player,playerVelocity,playerSpeedKnown,active
    local nativeFallbacks
    local hitListeners={}
    local guidedContactClassifier
    function R.active() return R.ready and A.active(R.config) end
    function R.priority(target,seconds)
        local dt=A.dt()
        if not R.active() or not finite(dt) or dt<=0 or dt>0.25
            or not A.playerAllowed(A.player()) then return false,"inactive" end
        if not A.nativePriority then return false,"unsupported" end
        return A.nativePriority(target,R.clock,seconds)
    end
    function R.priorityReady(target)
        local dt=A.dt()
        if not R.active() or not finite(dt) or dt<=0 or dt>0.25
            or not A.playerAllowed(A.player()) or not A.nativePriorityReady then return false end
        return A.nativePriorityReady(target,R.clock)
    end
    function R.clearPriority(target)
        if A.nativeClearPriority then A.nativeClearPriority(target) end
    end
    function R.onHit(fn)
        if type(fn)~="function" then error("onHit requires a function") end
        local subscription={fn=fn,active=true}
        hitListeners[#hitListeners+1]=subscription
        return function() subscription.active=false end
    end
    function R.setGuidedContactClassifier(fn)
        guidedContactClassifier=type(fn)=="function" and fn or nil
    end
    function R.reset(full)
        R.generation=R.generation+1; R.pairs={}; R.frame=nil; player=nil; active=false
        R.nativeContext=nil; R.path=nil; R.target=nil; R.hullContactAnchor=nil
        nativeFallbacks=nil
        if R.feedback then pcall(R.feedback.reset) end
        if A.nativeReset then A.nativeReset() end
        if full and A.reset then A.reset() end
    end
    local function ensure(collision)
        local frame=A.frame()
        if R.frame==frame then return active end
        R.frame=frame; active=false
        R.statistics.nativeTests=0; R.statistics.bufferReads=0; R.statistics.volumeQueries=0; R.statistics.rams=0; R.statistics.skillTests=0
        local dt=A.dt()
        if not finite(dt) or dt<=0 or dt>0.25 or not R.active() then return false end
        player=A.player()
        if not A.playerAllowed(player) or A.id(player.collision)~=A.id(collision) then return false end
        playerVelocity,playerSpeedKnown=A.nativePlayerVelocity(collision,player)
        active=true; R.statistics.frames=R.statistics.frames+1
        return true
    end
    local function weight(a)
        local key=a.spec and A.field(a.spec,"ship") or A.field("GoF2Remake.Data.Session","ShipIndex")
        local value=R.config.massOverrides[tostring(key)]
        if not finite(value) or value<=0 then value=A.nativeMass(a,R.config) end
        return math.max(R.config.minMass,math.min(R.config.maxMass,value))
    end
    local function emitManualImpact(detail,playerRequest,enemyRequest,playerProtected,playerReport,enemyReport,targetId)
        if not A.emit then return end
        if guidedContactClassifier then
            local ok,guided=pcall(guidedContactClassifier,targetId)
            if not ok then
                if A.warn then A.warn("diagnostic-classifier","无法判断接触是否来自制导冲撞；本次不发送诊断数据。") end
                return
            end
            if guided then return end
        end
        local function loss(report,key)
            if type(report)=="table" and finite(report[key]) and report[key]>=0 then return report[key] end
            return -1
        end
        A.emit("gof2_collision_damage:manual_hit_v1",
            detail.speed,detail.massA,detail.massB,detail.effectiveHealthA,detail.effectiveHealthB,
            detail.lossA,detail.lossB,detail.minSpeed,detail.divisor,detail.exponent,
            detail.multiplier,detail.baseCapFraction,detail.finalMultiplier,
            detail.requestedA,detail.requestedB,playerRequest,enemyRequest,playerProtected,
            loss(playerReport,"shield"),loss(playerReport,"armor"),loss(playerReport,"hull"),
            loss(enemyReport,"shield"),loss(enemyReport,"armor"),loss(enemyReport,"hull"),
            loss(detail.playerConfig,"shield"),loss(detail.playerConfig,"maxShield"),
            loss(detail.playerConfig,"armor"),loss(detail.playerConfig,"maxArmor"),
            loss(detail.playerConfig,"hull"),loss(detail.playerConfig,"maxHull"),detail.playerSpeed,
            loss(detail.enemyConfig,"shield"),loss(detail.enemyConfig,"maxShield"),
            loss(detail.enemyConfig,"armor"),loss(detail.enemyConfig,"maxArmor"),
            loss(detail.enemyConfig,"hull"),loss(detail.enemyConfig,"maxHull"),detail.enemySpeed)
    end
    -- Both the formula and the HUD use the very same pre-damage maxima.
    -- An unavailable diagnostic snapshot must not interrupt settlement.
    local function impactInputs(actor)
        local snapshot=nil
        if A.collisionSnapshot then
            local ok,result=pcall(A.collisionSnapshot,actor)
            if ok and type(result)=="table" then snapshot=result end
        end
        return A.baseHull(actor,snapshot)+A.baseArmor(actor,snapshot),snapshot
    end
    local function hit(a,pushNormal)
        if not active or not a or not A.npcAllowed(a) then return false end
        local normal=vec(pushNormal)
        if not normal or length(normal)<1e-6 then return false end
        normal=mul(normal,1/length(normal))
        local key=tostring(player.id)..":"..tostring(a.id)
        local pair=R.pairs[key] or {last=-math.huge,seen=-math.huge,latched=false}
        R.pairs[key]=pair; pair.seen=R.clock; pair.seenFrame=A.frame()
        R.statistics.contacts=R.statistics.contacts+1
        if pair.latched or R.clock-pair.last<R.config.graceSeconds then return true end
        local pv=playerVelocity or {x=0,y=0,z=0}
        local nv,enemySpeedKnown=A.nativeNpcVelocity(a)
        local playerSpeed,enemySpeed=length(pv),length(nv)
        if playerSpeed>R.config.teleportSpeedMps or enemySpeed>R.config.teleportSpeedMps then
            pair.latched=true
            R.statistics.teleports=R.statistics.teleports+1; return true
        end
        local n=mul(normal,-1)
        local speed=math.max(0,dot(sub(pv,nv),n))
        -- A wing or tangential hull slice can be reported before the nose in
        -- the same native pass. A zero-loss brush must not consume the hit.
        -- Avoid taking two HP snapshots again while resting or sliding.
        if pair.graze and (speed<R.config.minSpeed or speed<=pair.graze) then return true end
        local playerHealth,playerConfig=impactInputs(player)
        local enemyHealth,enemyConfig=impactInputs(a)
        local detail=balance.calculateDetailed(speed,weight(player),weight(a),playerHealth,enemyHealth,R.config)
        detail.playerConfig,detail.enemyConfig=playerConfig,enemyConfig
        detail.playerSpeed=playerVelocity and playerSpeedKnown~=false and playerSpeed or -1
        detail.enemySpeed=enemySpeedKnown~=false and enemySpeed or -1
        local dp,dn=detail.requestedA,detail.requestedB
        -- Native grace is per player, while pair latching is per enemy. Honor
        -- it before applying our player-side request as well: a previous
        -- native fallback or a second ship must not bypass the same grace.
        local grace=A.field(player.collision,"graceLeft",0)
        local playerProtected=finite(grace) and grace>0 and dp>=1
        if finite(grace) and grace>0 then dp=0 end
        if dp<1 and dn<1 then
            local first=not pair.graze
            if playerProtected then pair.latched=true else pair.graze=speed end
            if first then
                emitManualImpact(detail,0,0,playerProtected,{shield=0,armor=0,hull=0},{shield=0,armor=0,hull=0},a.targetId or A.id(a.target))
            end
            return true
        end
        pair.latched=true;pair.graze=nil
        pair.last=R.clock; R.statistics.hits=R.statistics.hits+1
        -- Native Ram sets grace before Damage too. If a damage callback fails
        -- after applying HP loss, the native fallback cannot apply it again.
        if A.nativeGrace then A.nativeGrace(player.collision,R.config.graceSeconds) end
        local epoch=R.generation
        local byNpc=math.max(0,-dot(nv,n))>math.max(0,dot(pv,n))+1
        local enemyReport,playerReport
        if dp<1 then playerReport={shield=0,armor=0,hull=0,total=0} end
        if dn<1 then enemyReport={shield=0,armor=0,hull=0,total=0} end
        if dn>=1 then
            enemyReport=A.damage(a,dn,byNpc,n)
        end
        if R.generation~=epoch or not A.playerAllowed(player) then return true end
        if dp>=1 then playerReport=A.damage(player,dp,true,normal) end
        if R.generation~=epoch then return true end
        -- Optional audio and particles must never run between the two HP calls.
        local handled=false
        if R.feedback then
            local ok,result=pcall(R.feedback.impact,a,enemyReport,player,playerReport,speed,n)
            handled=ok and result==true
            if not ok and A.warn then A.warn("ram-impact",result) end
        end
        if not handled and A.ramImpact and type(enemyReport)=="table" and R.config.soundVolume~=0 then
            pcall(A.ramImpact,a,enemyReport)
        end
        emitManualImpact(detail,dp>=1 and dp or 0,dn>=1 and dn or 0,
            playerProtected,playerReport,enemyReport,a.targetId or A.id(a.target))
        -- Equipment receives a local notification only after both damage
        -- requests have completed. Clearing its priority lease cannot reset
        -- the native scope or interrupt balanced player counter-damage.
        for i=1,#hitListeners do
            if R.generation~=epoch then break end
            local subscription=hitListeners[i]
            if subscription.active then
                local ok,err=pcall(subscription.fn,a.target,speed,dp,dn,a.targetId or A.id(a.target),playerReport,enemyReport,
                    n,playerSpeedKnown~=false and playerVelocity or nil,detail.lossA)
                if not ok then A.warn("hit-subscriber",err) end
            end
        end
        if R.config.debug then A.log(string.format("原生撞击 %.1f m/s；玩家 %.1f / 敌舰 %.1f；额外细检 %d",speed,dp,dn,R.statistics.nativeTests)) end
        return true
    end
    function R.nativeUpdate(original,self)
        -- A third-party reentrant call must not replace an outer native scope.
        if R.nativeContext~=nil or not ensure(self) then return original(self) end
        local beforeQueries=A.nativeStatistics and A.nativeStatistics.volumeQueries or 0
        local state=A.nativePrepare(self,player,R.config,R.clock)
        R.statistics.volumeQueries=(A.nativeStatistics and A.nativeStatistics.volumeQueries or 0)-beforeQueries
        local epoch,contacts=R.generation,R.statistics.contacts
        nativeFallbacks=nil
        R.nativeContext=self; R.path=nil; R.target=nil
        local result=table.pack(pcall(original,self))
        if result[1] and active and R.generation==epoch and R.statistics.contacts==contacts
            and R.statistics.rams==0 and A.nativeRefinePending and A.nativeRefinePending()
            and A.playerAllowed(player) and A.nativeRefinePriority then
            local ok,err=pcall(function()
                local budget=R.config.maxNativeTests-R.statistics.nativeTests
                if budget>0 then
                    local refined,tested=A.nativeRefinePriority(self,player,R.config,budget)
                    R.statistics.nativeTests=R.statistics.nativeTests+(tested or 0)
                    R.statistics.skillTests=R.statistics.skillTests+(tested or 0)
                    if refined and R.generation==epoch and A.playerAllowed(player) then
                        -- Only the original C# narrow phase may emit Ram.
                        -- The skill never directly submits collision damage.
                        A.call(self,"CheckHulls",false)
                        if R.generation==epoch and A.playerAllowed(player) and A.nativeFinishRefine then A.nativeFinishRefine(self,player) end
                    end
                end
            end)
            if not ok then result=table.pack(false,err) end
        end
        -- Unknown non-landmark hull Rams might precede a later identified
        -- hostile Ram in another hull slice. Defer only their native damage
        -- callback until this synchronous Update completes. If this frame had
        -- a classified ship contact, the bilateral mod settlement owns the
        -- player's collision damage. Otherwise replay native calls in order;
        -- Ram's Velocity getter reads the saved contact velocity only during
        -- replay, so a synchronous damage/controller callback cannot change
        -- the native environmental damage by altering flight state later.
        local fallbacks=nativeFallbacks
        nativeFallbacks=nil
        if result[1] and R.generation==epoch and R.statistics.contacts==contacts
            and A.playerAllowed(player) and fallbacks then
            local ok,err=pcall(function()
                for _,fallback in ipairs(fallbacks) do
                    if R.generation~=epoch or not A.playerAllowed(player) then break end
                    A.nativeReplayRam(fallback.original,fallback.self,fallback.normal,fallback.velocity)
                end
            end)
            if not ok then result=table.pack(false,err) end
        end
        R.nativeContext=nil; R.path=nil; R.target=nil
        -- This local state survives scene/death callbacks that reset R.
        local restored,restoreError=pcall(A.nativeRestore,state)
        if not restored then error(restoreError) end
        if not result[1] then error(result[2]) end
        return table.unpack(result,2,result.n)
    end
    function R.checkHulls(original,self,landmarks)
        if not active or R.nativeContext==nil then return original(self,landmarks) end
        local oldPath,oldTarget,oldAnchor=R.path,R.target,R.hullContactAnchor
        -- Landmark and asteroid contacts cannot read a stale enemy buffer.
        R.path=landmarks and "hulls-landmarks" or "hulls"; R.target=nil
        R.hullContactAnchor=not landmarks and vec(A.position(player)) or nil
        local result=table.pack(pcall(original,self,landmarks))
        R.path=oldPath; R.target=oldTarget; R.hullContactAnchor=oldAnchor
        if not result[1] then error(result[2]) end
        return table.unpack(result,2,result.n)
    end
    function R.volume(original,self,position)
        local epoch=R.generation
        local result=table.pack(original(self,position))
        if active and R.nativeContext~=nil and epoch==R.generation then
            R.target=A.nativeObstacleActor(self)
        end
        return table.unpack(result,1,result.n)
    end
    function R.ram(original,self,normal)
        if not active or R.nativeContext==nil then return original(self,normal) end
        R.statistics.rams=R.statistics.rams+1
        local actor=R.target
        R.target=nil
        if R.path=="hulls" then
            local budget=R.config.maxNativeTests-R.statistics.nativeTests
            if budget>0 then
                local tested
                local displacement=nil
                local current=vec(A.position(player))
                if R.hullContactAnchor and current then
                    displacement=sub(current,R.hullContactAnchor)
                    R.hullContactAnchor=current
                end
                actor,tested=A.nativeRamContact(self,player,normal,R.config,budget,displacement)
                R.statistics.nativeTests=R.statistics.nativeTests+(tested or 0)
                R.statistics.bufferReads=R.statistics.bufferReads+1
            end
        elseif R.path=="hulls-landmarks" then actor=nil end
        if hit(actor,normal) then return end
        if R.path=="hulls" then
            if not actor then
                R.statistics.unmatchedHullRams=R.statistics.unmatchedHullRams+1
                if R.config.debug then
                    A.log(string.format("舰体碰撞已触发，但敌舰关联失败；缓冲细检 %d/%d。",
                        R.statistics.nativeTests,R.config.maxNativeTests))
                end
            end
            if not nativeFallbacks then nativeFallbacks={} end
            nativeFallbacks[#nativeFallbacks+1]={original=original,self=self,normal=normal,
                velocity=A.nativePlayerVelocity(self,player)}
            return
        end
        return original(self,normal)
    end
    function R.tick(dt)
        if not finite(dt) or dt<=0 then return end
        R.clock=R.clock+math.min(dt,0.25)
        if next(R.pairs)==nil then return end
        local frame=A.frame()
        for key,pair in pairs(R.pairs) do
            if pair.seenFrame~=frame then
                if R.clock-pair.seen>=R.config.releaseSeconds then pair.latched=false;pair.graze=nil end
                if R.clock-pair.seen>2 then R.pairs[key]=nil end
            end
        end
    end
    return R
end
return M
