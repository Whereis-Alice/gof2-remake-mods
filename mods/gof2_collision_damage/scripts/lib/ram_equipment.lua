-- Inertial guidance equipment. Native Device UI/cooldown and native flight move.
-- This module never calls Target.Damage, moves NPCs, or scans the fleet.
local Guidance=require("lib.guidance")
local Recovery=require("lib.recovery")
local M={}
M.specs={
    {key="gof2_collision_damage:inertial_ram_1",speed=360,maxSpeed=900,range=2400,turnRate=5.1,duration=15,charge=0.5,boostFactor=2.8,soundSlot=1},
    {key="gof2_collision_damage:inertial_ram_2",speed=450,maxSpeed=1050,range=3600,turnRate=5.8,duration=20,charge=0.5,boostFactor=3.6,soundSlot=3},
    {key="gof2_collision_damage:inertial_ram_3",speed=540,maxSpeed=1200,range=4800,turnRate=6.5,duration=25,charge=0.5,boostFactor=4.5,soundSlot=5},
}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function vec(v)
    if not v then return nil end
    local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
    if ok and finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function mul(a,n) return {x=a.x*n,y=a.y*n,z=a.z*n} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function len(a) return math.sqrt(dot(a,a)) end
function M.new(game,A,R,specs)
    specs=specs or M.specs
    local E={ready=true,turnReady=true,state=nil,pendingUse=nil,last="待机",statistics={started=0,hits=0,cancelled=0,errors=0}}
    local Vector=game.type("UnityEngine.Vector3")
    local recovery=Recovery.new(game,A)
    local function clr(v) return Vector.__new(v.x,v.y,v.z) end
    local indices,lookedUp={},false
    local function field(o,k,default) return A.field(o,k,default) end
    local function set(o,k,v) return game.setField(o,k,v) end
    local function call(o,m,...) return game.call(o,m,...) end
    local function notice(text)
        E.last=text
        if A.notice then A.notice(text) elseif game.message then game.message(text) end
    end
    local function warn(text)
        E.statistics.errors=E.statistics.errors+1
        if A.warn then A.warn("ram-equipment",text) elseif A.log then A.log(text) end
    end
    local function feedback(name,...)
        local bank=R.feedback
        if not bank or not bank[name] then return nil end
        local ok,result=pcall(bank[name],...)
        if ok then return result end
        if A.warn then A.warn("equipment-fx-"..name,result) end
    end
    local function resolve()
        if lookedUp then return end
        lookedUp=true
        for _,s in ipairs(specs) do
            local ok,index=pcall(game.item,s.key)
            if ok and finite(index) and index>=0 then indices[index]=s end
        end
    end
    function E.promote(devices)
        resolve()
        local list=field(devices,"devices")
        if not list then return end
        for tier=#specs,1,-1 do
            local wanted=game.item(specs[tier].key)
            local count=field(list,"Count",0)
            for i=0,count-1 do
                local entry=game.get(list,i)
                if field(field(entry,"item"),"index")==wanted then
                    if i>0 then
                        call(list,"RemoveAt",i)
                        call(list,"Insert",0,entry)
                    end
                    break
                end
            end
        end
    end
    local function specOf(entry)
        resolve()
        local index=field(field(entry,"item"),"index")
        return finite(index) and indices[index] or nil
    end
    local function locked(devices)
        local weapons=field(devices,"weapons")
        return weapons and field(weapons,"LockTarget") or nil
    end
    local function position(target)
        return vec(field(field(target,"transform"),"position"))
    end
    local function actor(target)
        local object=target and A.component(target,"GoF2Remake.World.NpcShip")
        return object and A.npc(object) or nil
    end
    local function targetAllowed(target)
        if not target or not field(target,"Alive",false) or not field(target,"isShip",false)
            or field(target,"isPlayer",false) or not field(target,"hostileToPlayer",false)
            or field(target,"phased",false) or field(target,"playerProof",false)
            or field(target,"invulnerable",false) or not field(target,"isActiveAndEnabled",false)
            or field(target,"forwardTo")~=nil then return false end
        local a=actor(target)
        return a and A.npcAllowed(a) and a or false
    end
    local function playerAllowed(player,allowPausedProbe)
        local dt=A.dt and A.dt() or field("UnityEngine.Time","deltaTime",0)
        local pausedProbe=allowPausedProbe and finite(dt) and dt==0
        if not finite(dt) or (dt<=0 and not pausedProbe) or dt>0.25 then
            return false,"飞行模拟尚未恢复，请稍后再次使用冲撞器。"
        end
        if not E.ready or not R.ready then return false,"冲撞器接口尚未就绪。" end
        if not R.config.enabled then return false,"碰撞作战系统当前已关闭。" end
        if not R.active() then return false,"冲撞器仅能在单人太空飞行中使用。" end
        local allowed,reason=A.playerAllowed(player)
        if not allowed then return false,reason or "当前飞行状态无法启动冲撞器。" end
        if field("GoF2Remake.Flight.Navigation","InputHalted",false) then
            return false,"当前导航状态禁止手动操作。"
        end
        if field("GoF2Remake.Flight.Navigation","Cruising",false) then
            return false,"请先结束巡航再启动冲撞器。"
        end
        if field(player and player.object,"steeringLocked",false) then
            return false,"当前舰船操纵已锁定。"
        end
        return true
    end
    local function rawUnitMetres(player)
        local units=field(player and player.object,"metersPerUnit",0.05)
        return finite(units) and units>0 and units or 0.05
    end
    local function actualSpeed(player)
        local speed=field(player.object,"SpeedMetersPerSecond",0)
        if not finite(speed) or speed<0 then speed=0 end
        local model=field(player.object,"Model")
        local units=rawUnitMetres(player)
        local top=field(model,"TopSpeed",0)*units*1000
        if not finite(top) or top<0 then top=0 end
        return speed,top
    end
    local function geometry(npc)
        if not A.nativeHull then return nil end
        local ok,hull=pcall(A.nativeHull,npc)
        return ok and hull or nil
    end
    local function surface(target,npc,hull,p)
        local t=position(target)
        if not t then return nil end
        local r=field(target,"radius",10)
        if not finite(r) or r<1 then r=1 end
        if hull and vec(hull.center) and vec(hull.half) then
            local ok,center=pcall(call,npc.transform,"TransformPoint",clr(hull.center))
            center=ok and vec(center)
            if center then t=center end
            local d=sub(p,t)
            local length=len(d)
            if length>1e-6 then
                local dir=mul(d,1/length)
                local yes,localDir=pcall(call,npc.transform,"InverseTransformDirection",clr(dir))
                dir=yes and vec(localDir) or dir
                if dir then
                    local h=hull.half
                    local reach=math.huge
                    for _,k in ipairs({"x","y","z"}) do
                        if math.abs(dir[k])>1e-6 then reach=math.min(reach,h[k]/math.abs(dir[k])) end
                    end
                    if finite(reach) and reach>0 then r=reach end
                end
            end
        end
        local distance=len(sub(t,p))
        return math.max(0,distance-r),t,r
    end
    local function check(devices,spec,allowPausedProbe)
        if E.state then return nil,"冲撞器已经运行；再次按装置键可取消。" end
        if E.pendingRestore then return nil,"冲撞器仍在恢复飞行控制。" end
        local player=A.player()
        if not player then return nil,"玩家飞船尚未就绪。" end
        local ship=player.object
        if field(ship,"autopilotTarget")~=nil or field(ship,"DriveMs",0)>0 then
            return nil,"请先结束自动驾驶或其它推进装置。"
        end
        local target=locked(devices)
        local npc=targetAllowed(target)
        if not npc then return nil,"请先锁定一艘可攻击的敌舰；星门和空间站不能作为冲撞目标。" end
        local allowed,reason=playerAllowed(player,allowPausedProbe)
        if not allowed then return nil,reason end
        local p=A.position(player)
        local t=position(target)
        if not p or not t then return nil,"目标位置不可用。" end
        local hull=geometry(npc)
        local distance,center=surface(target,npc,hull,p)
        local speed,top=actualSpeed(player)
        -- Do not demand a minimum run-up: calibration leaves the pilot in
        -- control, so lateral drift or an approaching target must not block use.
        if distance>spec.range then
            return nil,string.format("距目标 %.0f 米，冲撞器启动距离为 %d 米。",distance,spec.range)
        end
        if speed>spec.maxSpeed then return nil,"当前航速过高，请减速后启动冲撞器。" end
        return {player=player,target=target,npc=npc,hull=hull,position=p,targetPosition=center or t,
            wanted=math.min(spec.maxSpeed,math.max(spec.speed,speed*1.15,top*spec.boostFactor))}
    end
    local function sameNumber(a,b) return finite(a) and finite(b) and a==b end
    local function restore(s)
        local first=nil
        -- game.off restores the autopilot delegate only if it still owns it.
        if s.guideHandle then
            local ok,err=pcall(game.off,s.guideHandle)
            if ok then s.guideHandle=nil elseif not first then first=err end
        end
        local ownDrive=s.driveWritten~=nil and sameNumber(field(s.ship,"DriveMs"),s.driveWritten)
        if ownDrive then
            local ok,err=pcall(set,s.ship,"DriveMs",s.oldDrive)
            if not ok and not first then first=err end
        end
        local model=field(s.ship,"Model")
        local ownThrottle=model==s.model and s.throttleWritten~=nil and sameNumber(field(model,"Throttle"),s.throttleWritten)
        if ownThrottle then
            local ok,err=pcall(call,s.ship,"SetThrottle",s.oldThrottle)
            if not ok and not first then first=err end
        end
        local respond=s.response and not first and ownDrive and ownThrottle and
            field(model,"FreeFlight",false)==s.freeFlight and recovery.pilotControl(s.ship)
        -- A confirmed strike returns its residual velocity directly to free
        -- flight. An abort still returns the pre-dash vector. Never replace
        -- a velocity another controller already supplied.
        local retry=s.pendingFree
        s.pendingFree=nil
        if (ownDrive or (retry and recovery.pilotControl(s.ship))) and s.freeFlight
                and model==s.model and s.oldFree then
            local current=vec(field(model,"FreeVelocity"))
            local forward=vec(field(field(s.ship,"transform"),"forward"))
            local units=field(s.ship,"metersPerUnit",0.05)
            if current and forward and finite(units) and units>0 then
                local expected=retry or mul(forward,s.driveWritten/(units*1000))
                if len(sub(current,expected))<1e-4 then
                    local velocity=s.oldFree
                    if respond then velocity=clr(mul(s.response.velocity,1/(units*1000))) end
                    local ok,err=pcall(set,model,"FreeVelocity",velocity)
                    if not ok then
                        -- DriveMs may already be restored on retry. Only
                        -- reclaim the exact vector we failed to release.
                        s.pendingFree=expected
                        if not first then first=err end
                    end
                end
            end
        end
        if first then error(first) end
        return respond and not s.freeFlight
    end
    function E.stop(reason,cancelRules)
        local s=E.state
        if not s then return end
        E.state=nil
        if cancelRules~=false and s.rules then
            local ok,err=pcall(game.call,s.rules,"Cancel")
            if not ok then warn("冲撞器冷却切换失败："..tostring(err)) end
        end
        local cleared,clearError=pcall(R.clearPriority,s.target)
        local ok,beginRecovery=pcall(restore,s)
        if not ok then
            s.response=nil
            E.pendingRestore=s
            warn("冲撞器还原失败："..tostring(beginRecovery))
        elseif beginRecovery then
            local pass,errorText=pcall(recovery.begin,s,rawUnitMetres(s.player))
            if not pass then recovery.clear();warn(errorText) end
        end
        feedback("finish",s,reason~=nil and not s.hit)
        if not cleared then warn("冲撞器目标租约释放失败："..tostring(clearError)) end
        if reason then notice(reason) end
    end
    local function ownedSound(devices,entry,spec)
        local ok,err=pcall(function()
            -- Never borrow the base Fusion Hook shot. When our optional
            -- bank is missing, use only the matching stock booster.
            local audio=(A.call0 or A.call)("GoF2Remake.Flight.CombatAudio","Load")
            local clips=audio and field(audio,"boosters")
            local slot=spec.soundSlot or 1
            local clip=nil
            if type(clips)=="table" then clip=clips[slot]
            elseif clips then
                local yes,value=pcall(game.get,clips,slot-1)
                if yes then clip=value end
            end
            if clip then
                local sfx=field(devices,"sfx")
                if sfx then
                    clip=A.call("GoF2Remake.Modding.ModSounds","Get",clip) or clip
                    local gain=field("GoF2Remake.Data.Settings","SfxVolume",1)
                    if not finite(gain) then gain=1 end
                    -- Native booster event gains are around 0.2, rather than
                    -- the full-scale device shot used by guns and EMP bursts.
                    call(sfx,"PlayOneShot",clip,math.max(0,math.min(1,gain))*0.2)
                else call(devices,"Play",clip) end
            end
        end)
        if not ok and A.log then A.log("冲撞器音效不可用："..tostring(err)) end
    end
    function E.canFire(original,devices,entry)
        local spec=specOf(entry)
        if not spec then return original(devices,entry) end
        local dt=A.dt and A.dt() or field("UnityEngine.Time","deltaTime",0)
        local ok,start=pcall(check,devices,spec,finite(dt) and dt==0)
        if not ok then warn(start); return false end
        return start~=nil
    end
    function E.turnScale(original,model)
        local scale=original(model)
        local s=E.state
        if s and s.phase=="dashing" and model==s.model then
            return s.turnScale or scale
        end
        return scale
    end
    function E.fire(original,devices,entry)
        local spec=specOf(entry)
        if not spec then return original(devices,entry) end
        E.pendingUse=nil
        -- An owned device must never fall back to the unrelated Fusion Hook.
        local leasedTarget=nil
        local ok,err=pcall(function()
            local start,reason=check(devices,spec)
            if not start then
                pcall(game.call,field(entry,"rules"),"Cancel")
                notice(reason); return
            end
            -- CanFire is only a probe. A real native activation acquires the
            -- lease, while calibration and active ticks renew it thereafter.
            if not R.priority(start.target,0.6) then
                pcall(game.call,field(entry,"rules"),"Cancel")
                notice("敌舰暂时不能进入碰撞制导。"); return
            end
            leasedTarget=start.target
            recovery.clear()
            local ship=start.player.object
            local model=field(ship,"Model")
            local s={owner=devices,entry=entry,rules=field(entry,"rules"),spec=spec,player=start.player,
                ship=ship,model=model,target=start.target,targetId=A.id(start.target),npc=start.npc,hull=start.hull,
                ownerId=A.id(devices),entryIndex=field(field(entry,"item"),"index"),
                wanted=start.wanted,elapsed=0,phase="charging",lastAim=start.targetPosition,
                oldDrive=field(ship,"DriveMs",0),oldThrottle=field(model,"Throttle",1),
                oldFree=field(model,"FreeVelocity"),freeFlight=field(model,"FreeFlight",false)}
            E.state=s
            s.aim=clr(s.lastAim)
            if not feedback("charge",s) and R.config.soundVolume~=0 then ownedSound(devices,entry,spec) end
            E.statistics.started=E.statistics.started+1
            -- The requested pre-hit cue is a single concise line after the
            -- 0.5 s calibration, when guided propulsion actually takes over.
        end)
        if not ok then
            warn(err)
            if E.state then E.stop("冲撞器已安全停止：接口异常。")
            else
                if leasedTarget then pcall(R.clearPriority,leasedTarget) end
                notice("冲撞器已安全停止：接口异常。")
            end
            pcall(game.call,field(entry,"rules"),"Cancel")
        end
    end
    function E.ending(original,devices,entry)
        if not specOf(entry) then return original(devices,entry) end
        if E.state and E.state.ownerId==A.id(devices)
            and E.state.entryIndex==field(field(entry,"item"),"index") then E.stop("冲撞器进入冷却。",false) end
    end
    function E.use(original,devices,slot,longRange)
        local entries=field(devices,"Devices")
        local ok,entry=pcall(game.get,entries,slot)
        local spec=ok and entry and specOf(entry) or nil
        if spec and E.state and E.state.ownerId==A.id(devices)
            and E.state.entryIndex==field(field(entry,"item"),"index") then
            E.pendingUse=nil
            E.statistics.cancelled=E.statistics.cancelled+1
            E.stop("冲撞器已取消，进入冷却。")
            return
        end
        if not spec then return original(devices,slot,longRange) end
        local dt=A.dt and A.dt() or field("UnityEngine.Time","deltaTime",0)
        local timeScale=field("UnityEngine.Time","timeScale",1)
        if finite(dt) and dt==0 and finite(timeScale) and timeScale>0 then
            E.pendingUse={devices=devices,slot=slot,longRange=longRange,
                ownerId=A.id(devices),entryIndex=field(field(entry,"item"),"index"),spec=spec}
            return
        end
        if finite(dt) and dt==0 and finite(timeScale) and timeScale<=0 then
            return original(devices,slot,longRange)
        end
        local start,reason=check(devices,spec)
        if not start then notice(reason); return end
        return original(devices,slot,longRange)
    end
    local function tick(dt)
        local pending=E.pendingUse
        if pending then
            local timeScale=field("UnityEngine.Time","timeScale",1)
            if finite(timeScale) and timeScale<=0 then
                E.pendingUse=nil
            elseif finite(dt) and dt>0 and dt<=0.25 and finite(timeScale) and timeScale>0 then
                E.pendingUse=nil
                local entries=field(pending.devices,"Devices")
                local yes,entry=pcall(game.get,entries,pending.slot)
                local sameEntry=yes and entry and field(field(entry,"item"),"index")==pending.entryIndex
                local player=A.player()
                local activeDevices=player and A.component(player.object,"GoF2Remake.Flight.PlayerDevices") or nil
                local sameOwner=activeDevices and A.id(activeDevices)==pending.ownerId
                if E.ready and sameEntry and sameOwner
                    and not E.state and not E.pendingRestore then
                    local currentSpec=specOf(entry)
                    local start,reason=nil,nil
                    if currentSpec then start,reason=check(pending.devices,currentSpec)
                    else reason="冲撞器装备已发生变化，请重新选择。" end
                    if not start then notice(reason)
                    else
                        -- Re-enter public Use so the patch receives a fresh native continuation.
                        local ok,err=pcall(call,pending.devices,"Use",pending.slot,pending.longRange)
                        if not ok then warn(err); notice("冲撞器启动失败，请查看模组日志。") end
                    end
                end
            end
        end
        local s=E.state
        if not s then return end
        if s.engineAudio then feedback("pause",s,dt==0) end
        if not finite(dt) or dt<=0 then return end
        if dt>0.25 then E.stop("冲撞器已停止：飞行帧间隔过长。"); return end
        if not playerAllowed(s.player) then E.stop("冲撞器已停止：飞行控制不可用。"); return end
        if field(s.rules,"Active",false)~=true then E.stop("冲撞器进入冷却。",false); return end
        local lock=locked(s.owner)
        if not lock or A.id(lock)~=s.targetId or not targetAllowed(s.target) then
            E.stop("冲撞器已停止：锁定目标失效。"); return
        end
        if s.driveWritten~=nil and not sameNumber(field(s.ship,"DriveMs"),s.driveWritten) then
            E.stop("冲撞器已停止：其它推进系统接管。"); return
        end
        if s.phase=="dashing" then
            if field(s.ship,"Model")~=s.model then
                E.stop("冲撞器已停止：舰船飞行模型已切换。"); return
            end
            local calls=s.guideCalls or 0
            if calls==(s.guideObserved or 0) then s.guideMissed=(s.guideMissed or 0)+1
            else s.guideMissed=0; s.guideObserved=calls end
            if s.guideMissed>=2 then
                E.stop("冲撞器已停止：其它制导系统接管。"); return
            end
        end
        local p=A.position(s.player)
        local distance,t=nil,nil
        if p then distance,t=surface(s.target,s.npc,s.hull,p) end
        if not p or not t then E.stop("冲撞器已停止：目标位置不可用。"); return end
        if distance>s.spec.range*1.5 then E.stop("冲撞器已停止：目标脱离射程。"); return end
        local factor=field("GoF2Remake.Flight.TimeExtender","PlayerFactor",1)
        if not finite(factor) or factor<=0 then factor=1 end
        local playerDt=dt*factor
        s.elapsed=s.elapsed+playerDt
        if s.elapsed>s.spec.duration then E.stop("冲撞器已停止：追击超时。"); return end
        local accepted=R.priority(s.target,0.6)
        if not accepted then E.stop("冲撞器已停止：碰撞制导不可用。"); return end
        if s.phase=="dashing" and not R.priorityReady(s.target) then
            E.stop("冲撞器已停止：目标碰撞资格发生变化。"); return
        end
        if s.phase=="charging" then
            if s.elapsed<s.spec.charge then return end
            if not R.priorityReady(s.target) then
                if s.elapsed>1.25 then E.stop("冲撞器已停止：目标碰撞体尚未就绪。") end
                return
            end
            -- Nothing was owned during calibration. Respect a controller that
            -- took over meanwhile, and capture the pilot's latest native state.
            if field(s.ship,"autopilotTarget")~=nil or field(s.ship,"DriveMs",0)>0 then
                E.stop("冲撞器已停止：其它飞行系统接管。"); return
            end
            local speed,top=actualSpeed(s.player)
            if speed>s.spec.maxSpeed then E.stop("冲撞器已停止：当前航速过高。"); return end
            s.wanted=math.min(s.spec.maxSpeed,math.max(s.spec.speed,speed*1.15,top*s.spec.boostFactor))
            s.model=field(s.ship,"Model")
            s.oldDrive=field(s.ship,"DriveMs",0)
            s.oldThrottle=field(s.model,"Throttle",1)
            s.oldFree=field(s.model,"FreeVelocity")
            s.freeFlight=field(s.model,"FreeFlight",false)
            local stats=field(s.ship,"stats")
            local handling=field(stats,"handling",130)
            local upgrades=field(stats,"handlingUpgrades",0)
            s.baseTurn=math.min(4,math.max(0.25,handling/100+0.2*upgrades+2.7))
            s.phase="dashing"
            s.guideCalls=0; s.guideObserved=0; s.guideMissed=0
            -- Only the dash owns steering. Calibration preserves native flight.
            -- This callback returns cached data and a pure Lua observation count;
            -- it never reads a possibly destroyed target from C# movement.
            s.guideHandle=game.hook(s.ship,"autopilotTarget",function()
                s.guideCalls=s.guideCalls+1
                return s.aim
            end)
            call(s.ship,"SetThrottle",1)
            s.throttleWritten=field(s.model,"Throttle",1)
            call(s.model,"UpdateCruise",true,400)
            feedback("launch",s)
            notice("冲撞制导启动。")
        end
        -- Movement and steering both use the player clock. NPC m/s are in world time.
        local impairment=field(s.ship,"impairment",1)
        if not finite(impairment) or impairment<=0 then
            E.stop("冲撞器已停止：推进系统状态不稳定。"); return
        end
        local movementDt=playerDt*impairment
        local web=field(s.ship,"WebFactor",1)
        if not finite(web) or web<0 then web=1 end
        local forward=vec(field(s.player.transform,"forward"))
        if not forward or len(forward)<1e-6 then E.stop("冲撞器已停止：舰首方向不可用。"); return end
        local right=vec(field(s.player.transform,"right"))
        local native,known=A.nativeNpcVelocity(s.npc)
        local velocity=known~=false and vec(native) or nil
        if not velocity and s.sample and s.sampleTime then
            local observed=mul(sub(t,s.sample),1/s.sampleTime)
            if len(observed)<(R.config.teleportSpeedMps or 3000) then velocity=observed end
        end
        s.sample=t; s.sampleTime=dt
        if not velocity or len(velocity)>(R.config.teleportSpeedMps or 3000) then velocity={x=0,y=0,z=0} end
        local command,speed,scale,intercept=Guidance.solve(p,t,velocity,forward,right,
            s.wanted,dt,movementDt,web,s.baseTurn,s.spec.turnRate,E.turnReady)
        s.turnScale=scale; s.lastAim=intercept; s.aim=clr(command)
        set(s.ship,"DriveMs",speed)
        s.driveWritten=field(s.ship,"DriveMs",speed)
        if s.engineAudio then feedback("step",s,dt,speed) end
        call(s.model,"UpdateCruise",true,dt*1000)
    end
    function E.tick(dt)
        if recovery.active then
            local ok,err=pcall(recovery.tick,dt,playerAllowed)
            if not ok then recovery.clear();warn(err) end
        end
        if E.pendingRestore then
            local s=E.pendingRestore
            local ok=pcall(restore,s)
            if ok then E.pendingRestore=nil end
            return
        end
        local ok,err=pcall(tick,dt)
        if not ok then warn(err); E.stop("冲撞器已安全停止：飞行接口异常。") end
    end
    function E.reset()
        recovery.clear()
        E.pendingUse=nil
        E.stop(nil)
        if E.pendingRestore then
            local ok=pcall(restore,E.pendingRestore)
            if ok then E.pendingRestore=nil end
        end
    end
    function E.database()
        E.reset(); feedback("reset"); indices={}; lookedUp=false
    end
    function E.status()
        return {phase=E.state and E.state.phase or E.pendingUse and "pending" or recovery.active and "recovery" or "idle",last=E.last,started=E.statistics.started,
            hits=E.statistics.hits,cancelled=E.statistics.cancelled,errors=E.statistics.errors}
    end
    function E.isGuidedTarget(targetId)
        return E.state~=nil and E.state.targetId==targetId
    end
    local function lossText(report)
        if type(report)~="table" then return "实损未读取" end
        for _,key in ipairs({"total","shield","armor","hull"}) do
            if not finite(report[key]) or report[key]<0 then return "实损未读取" end
        end
        return string.format("实损 %.0f（盾损 %.0f／甲损 %.0f／船体损失 %.0f）",
            report.total,report.shield,report.armor,report.hull)
    end
    E.unsubscribe=R.onHit(function(target,speed,playerDamage,enemyDamage,targetId,playerReport,enemyReport,normal,velocity,loss)
        local s=E.state
        if recovery.active then recovery.clear() end
        if s and (targetId or A.id(target))==s.targetId then
            if s.phase=="dashing" then
                s.hit=true
                s.response=Recovery.response(velocity,normal,loss)
                E.statistics.hits=E.statistics.hits+1
                E.stop(string.format("冲撞命中 %.0f m/s；敌舰提交 %.0f，%s；玩家提交 %.0f，%s。",
                    speed or 0,math.max(0,enemyDamage or 0),lossText(enemyReport),
                    math.max(0,playerDamage or 0),lossText(playerReport)))
            else E.stop("校准时已发生接触，冲撞器进入冷却。") end
        end
    end)
    return E
end
return M
