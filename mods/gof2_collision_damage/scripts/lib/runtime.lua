-- Contact-driven damage. The original C# pipeline keeps its own collision work.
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
        nativeContext=nil,path=nil,target=nil,statistics={contacts=0,hits=0,errors=0,nativeTests=0,nativeQueries=0,teleports=0}}
    local player,playerVelocity,active
    function R.active() return R.ready and A.active(R.config) end
    function R.reset(full)
        R.generation=R.generation+1; R.pairs={}; R.frame=nil; player=nil; active=false
        R.nativeContext=nil; R.path=nil; R.target=nil
        if A.nativeReset then A.nativeReset() end
        if full and A.reset then A.reset() end
    end
    local function ensure(collision)
        local frame=A.frame()
        if R.frame==frame then return active end
        R.frame=frame; active=false
        R.statistics.nativeTests=0; R.statistics.nativeQueries=0; R.statistics.nativeBuffers=0
        local dt=A.dt()
        if not finite(dt) or dt<=0 or dt>0.25 then return false end
        if not R.active() then return false end
        player=A.player()
        if not A.playerAllowed(player) then return false end
        if collision and A.id(player.collision)~=A.id(collision) then return false end
        playerVelocity=A.nativePlayerVelocity(player.collision); active=true
        return true
    end
    local function weight(a)
        local key=a.spec and A.field(a.spec,"ship") or A.field("GoF2Remake.Data.Session","ShipIndex")
        local value=R.config.massOverrides[tostring(key)]
        if not finite(value) or value<=0 then value=A.nativeMass(a,R.config) end
        return math.max(R.config.minMass,math.min(R.config.maxMass,value))
    end
    local function hit(a,pushNormal,npcVelocity)
        if not active or not a or not A.npcAllowed(a) then return false end
        local normal=vec(pushNormal)
        if not normal or length(normal)<1e-6 then return false end
        normal=mul(normal,1/length(normal))
        local key=tostring(player.id)..":"..tostring(a.id)
        local pair=R.pairs[key] or {last=-math.huge,seen=-math.huge,latched=false}
        R.pairs[key]=pair; pair.seen=R.clock; pair.seenFrame=A.frame()
        R.statistics.contacts=R.statistics.contacts+1
        if pair.latched or R.clock-pair.last<R.config.graceSeconds then return true end
        pair.latched=true
        local pv=playerVelocity or {x=0,y=0,z=0}
        local nv=npcVelocity or A.nativeNpcVelocity(a)
        if length(pv)>R.config.teleportSpeedMps or length(nv)>R.config.teleportSpeedMps then
            R.statistics.teleports=R.statistics.teleports+1; return true
        end
        local n=mul(normal,-1)
        local speed=math.max(0,dot(sub(pv,nv),n))
        local dp,dn=balance.calculate(speed,weight(player),weight(a),A.baseHull(player),A.baseHull(a),R.config)
        if dp<1 and dn<1 then return true end
        pair.last=R.clock; R.statistics.hits=R.statistics.hits+1
        local epoch=R.generation
        local byNpc=math.max(0,-dot(nv,n))>math.max(0,dot(pv,n))+1
        if dn>=1 then A.damage(a,dn,byNpc,n) end
        if R.generation~=epoch then return true end
        if dp>=1 then A.damage(player,dp,true,normal) end
        if R.generation~=epoch then return true end
        if R.config.debug then A.log(string.format("原生接触 %.1f m/s；玩家 %.1f / 敌舰 %.1f",speed,dp,dn)) end
        return true
    end
    function R.scoped(original,self,path,...)
        local oldPath,oldTarget=R.path,R.target
        R.path=path; R.target=nil
        local result=table.pack(pcall(original,self,...))
        R.path=oldPath; R.target=oldTarget
        if not result[1] then error(result[2]) end
        return table.unpack(result,2,result.n)
    end
    function R.noteSolid(body,solid)
        if R.nativeContext~=nil and R.path=="hulls" then R.target=solid and A.field(body,"target") or nil end
    end
    function R.noteVolume(obstacle)
        if R.nativeContext~=nil and R.path=="volumes" then R.target=A.obstacleTarget(obstacle) end
    end
    function R.ram(original,self,normal)
        if active and R.nativeContext~=nil and R.target~=nil then
            local npc=A.component(R.target,"GoF2Remake.World.NpcShip")
            local actor=npc and A.npc(npc)
            if hit(actor,normal) then return end
        end
        return original(self,normal)
    end
    local function consume(self,contacts,epoch)
        local corrected=false
        for _,contact in ipairs(contacts) do
            if R.generation~=epoch or not A.playerAllowed(player) then break end
            local normal,depth=contact.normal,contact.depth
            if corrected then
                if contact.stop then break end
                if R.statistics.nativeTests>=R.config.maxNativeTests then break end
                -- Rechecks share the collection budget; they are also native
                -- ComputePenetration calls, not free bookkeeping.
                R.statistics.nativeTests=R.statistics.nativeTests+1
                normal,depth=A.nativeRecheck(contact)
            end
            if normal and A.npcAllowed(contact.actor) then
                hit(contact.actor,normal)
                if R.generation~=epoch or not A.playerAllowed(player) then break end
                A.nativeApply(player,self,contact,normal,depth); corrected=true
            end
        end
        if corrected then A.pushFeedback(player) end
    end
    function R.pushHulls(original,self,shape,landmarks)
        local epoch=R.generation
        local result=table.pack(R.scoped(original,self,"hulls",shape,landmarks))
        local budget=R.config.maxNativeTests-R.statistics.nativeTests
        if active and not landmarks and R.nativeContext~=nil and epoch==R.generation and budget>0 then
            local contacts,tested=A.nativeOverlap(self,player,shape,R.config,budget)
            R.statistics.nativeTests=R.statistics.nativeTests+tested
            R.statistics.nativeBuffers=(R.statistics.nativeBuffers or 0)+1
            consume(self,contacts,epoch)
        end
        return table.unpack(result,1,result.n)
    end
    function R.sweepHulls(original,self)
        local epoch=R.generation
        local start=A.field(self,"hasLastPosition",false) and vec(A.field(self,"lastPosition")) or nil
        local before=active and A.position(player)
        local result=table.pack(R.scoped(original,self,"sweep"))
        local after=active and A.position(player)
        local budget=R.config.maxNativeTests-R.statistics.nativeTests
        if active and epoch==R.generation and start and before and after and budget>0
            and length(sub(before,after))<=R.config.separationSkinMeters then
            local contacts,tested=A.nativeSweep(self,player,start,R.config,budget)
            R.statistics.nativeTests=R.statistics.nativeTests+tested
            R.statistics.nativeBuffers=(R.statistics.nativeBuffers or 0)+1
            consume(self,contacts,epoch)
        end
        return table.unpack(result,1,result.n)
    end
    function R.nativeUpdate(original,self)
        ensure(self)
        if active then playerVelocity=A.nativePlayerVelocity(self) end
        local epoch=R.generation
        local start=A.field(self,"hasLastPosition",false) and vec(A.field(self,"lastPosition")) or nil
        local before=active and A.position(player)
        R.nativeContext=self; R.target=nil; R.path=nil
        local result=table.pack(pcall(original,self))
        R.nativeContext=nil; R.target=nil; R.path=nil
        if not result[1] then error(result[2]) end
        if not active or R.generation~=epoch or not A.playerAllowed(player) then return table.unpack(result,2,result.n) end
        local after=A.position(player)
        if before and after and length(sub(after,before))>R.config.separationSkinMeters then start=nil end
        local budget=R.config.maxNativeTests-R.statistics.nativeTests
        if budget>0 and A.nativeOriginal then
            local contacts,tested=A.nativeOriginal(self,player,start,R.config,budget)
            R.statistics.nativeTests=R.statistics.nativeTests+(tested or 0)
            consume(self,contacts,epoch)
        end
        return table.unpack(result,2,result.n)
    end
    function R.smep(original,self)
        if not ensure(nil) then return original(self) end
        local epoch=R.generation
        local a=A.npc(self)
        if not a then return original(self) end
        local before=A.position(a)
        if not before then return original(self) end
        -- This method is only reached for a SMEP controller moved this frame;
        -- capture its native velocity before its own correction overwrites it.
        local raw=vec(A.field(self,"es2Vel"))
        local velocity=raw and mul(raw,0.05)
        local result=table.pack(pcall(original,self))
        if not result[1] then error(result[2]) end
        if R.generation~=epoch or not player then return table.unpack(result,2,result.n) end
        local after=A.position(a)
        local budget=R.config.maxNativeTests-R.statistics.nativeTests
        if budget>0 and after and length(sub(after,before))>0.001 and A.playerAllowed(player) and A.npcAllowed(a) then
            local actor,normal,tested=A.nativeSmepContact(player.collision,self,before,after,budget)
            R.statistics.nativeTests=R.statistics.nativeTests+(tested or 0)
            if actor and normal then hit(actor,normal,velocity) end
        end
        return table.unpack(result,2,result.n)
    end
    function R.tick(dt)
        -- Pausing freezes grace and contact latches. A stalled frame must not
        -- erase them and make a continuously touching ship take another hit.
        if not finite(dt) or dt<=0 then return end
        R.clock=R.clock+math.min(dt,0.25)
        if next(R.pairs)==nil then return end
        local frame=A.frame()
        for key,pair in pairs(R.pairs) do
            -- A low-FPS frame may itself exceed releaseSeconds. A contact
            -- observed this frame is still touching after advancing its clock.
            if pair.seenFrame~=frame then
                if R.clock-pair.seen>=R.config.releaseSeconds then pair.latched=false end
                if R.clock-pair.seen>2 then R.pairs[key]=nil end
            end
        end
    end
    return R
end
return M
