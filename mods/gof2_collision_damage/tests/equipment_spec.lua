-- Real equipment module with CLR-shaped native Device/flight/priority fixtures.
return function(Equipment)
    local count=0
    local function check(ok,message) count=count+1; assert(ok,message) end
    local function near(a,b,message) check(math.abs(a-b)<1e-6,message) end
    local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
    local function fixture(tier)
        tier=tier or 1
        local f={fields=0,calls={},nativeOriginal=0,messages={},warnings={},priority=0,clears=0,hookOff=0,timeScale=1}
        local function transform(p)
            local t={position=p or v(),forward=v(1),lossyScale=v(1,1,1)}
            function t:TransformPoint(x) return v(self.position.x+x.x,self.position.y+x.y,self.position.z+x.z) end
            function t:InverseTransformDirection(x) return x end
            return t
        end
        f.model={TopSpeed=2,Throttle=0.4,FreeFlight=true,FreeVelocity=v(2),CruiseVisual=0,TurnScale=0.15}
        function f.model:UpdateCruise(on,ms) self.CruiseVisual=on and 1 or 0 end
        f.ship={id=1,Model=f.model,transform=transform(),metersPerUnit=0.05,SpeedMetersPerSecond=100,
            DriveMs=0,steeringLocked=false}
        function f.ship:SetThrottle(n) self.Model.Throttle=n end
        f.player={id=1,kind="player",object=f.ship,transform=f.ship.transform,collision={probe={radius=3}},allowed=true}
        f.target={id=2,Alive=true,isShip=true,hostileToPlayer=true,isActiveAndEnabled=true,radius=10,transform=transform(v(2500))}
        f.npc={id=20,object={id=20},target=f.target,transform=f.target.transform,allowed=true,velocity=v()}
        f.target.npc=f.npc
        f.rules={Active=true,available=true,cancelled=0}
        function f.rules:Cancel() self.cancelled=self.cancelled+1;self.Active=false;self.cooldown=true; return true end
        f.entry={item={index=500+tier},rules=f.rules}
        local mounted={f.entry}
        f.devices={id=30,weapons={LockTarget=f.target},Devices=mounted,devices=mounted}
        local A={}
        function A.field(o,k,default)
            f.fields=f.fields+1
            if type(o)=="string" then
                if k=="InputHalted" then return f.halted or false end
                if k=="Cruising" then return f.cruising or false end
                if k=="PlayerFactor" then return f.factor or 1 end
                if k=="timeScale" then return f.timeScale end
                return default
            end
            if type(o)=="table" and k=="Count" then return #o end
            local value=type(o)=="table" and o[k] or nil
            return value==nil and default or value
        end
        function A.id(o) return o and o.id or tostring(o) end
        function A.player() return f.player end
        function A.dt() return f.dt or 1/60 end
        function A.playerAllowed(p) return p and p.allowed end
        function A.component(target,name)
            if target==f.ship and name=="GoF2Remake.Flight.PlayerDevices" then return f.devices end
            return target.npc and target.npc.object
        end
        function A.npc(object) return object==f.npc.object and f.npc or nil end
        function A.npcAllowed(a) return a and a.allowed end
        function A.nativeNpcVelocity(a) return a.velocity end
        function A.nativeHull() return f.hull end
        function A.position(a) return a.transform and a.transform.position end
        function A.notice(t) f.messages[#f.messages+1]=t end
        function A.warn(_,t) f.warnings[#f.warnings+1]=t end
        function A.log(t) f.messages[#f.messages+1]=t end
        local R={ready=true,config={enabled=true}}
        function R.active() return f.active~=false end
        function R.priority(t,ttl) f.priority=f.priority+1;f.priorityTarget=t;f.priorityTTL=ttl;return f.accepted~=false end
        function R.priorityReady() return f.ready~=false end
        function R.clearPriority(t) f.clears=f.clears+1;f.cleared=t end
        function R.onHit(fn) f.listener=fn; return function() f.listener=nil end end
        local game={}
        function game.type() return {__new=v} end
        function game.item(key)
            local id=tonumber(key:match("inertial_ram_(%d)$"))
            return id and 500+id or -1
        end
        function game.get(list,i) return list and list[i+1] end
        function game.setField(o,k,value)
            if f.setError==k then error("field failure") end
            o[k]=value
        end
        function game.call(o,m,...)
            f.calls[m]=(f.calls[m] or 0)+1
            if f.callError==m then error("call failure") end
            if o==f.devices and m=="Use" then return f.e.use(f.original,o,...) end
            if type(o)=="table" and m=="RemoveAt" then table.remove(o,select(1,...)+1); return end
            if type(o)=="table" and m=="Insert" then
                local index,value=...
                table.insert(o,index+1,value)
                return
            end
            if o=="GoF2Remake.Flight.WeaponFx" and m=="Load" then return not f.fxMissing and {Shot={clip=true}} or nil end
            if o=="GoF2Remake.Flight.CombatAudio" and m=="Load" then return f.combatAudio end
            local method=type(o)=="table" and o[m]
            if method then return method(o,...) end
            return nil
        end
        function game.hook(o,k,fn)
            if f.hookError then error("hook failure") end
            local h={object=o,key=k,old=o[k],written=function() return fn(nil) end}
            o[k]=h.written
            return h
        end
        function game.off(h)
            f.hookOff=f.hookOff+1
            if h.object[h.key]==h.written then h.object[h.key]=h.old end
        end
        A.call=game.call
        f.game,f.A,f.R=game,A,R
        f.e=Equipment.new(game,A,R)
        function f.original() f.nativeOriginal=f.nativeOriginal+1;return "native" end
        function f.begin()
            check(f.e.canFire(f.original,f.devices,f.entry),"valid mounted device can fire")
            f.e.fire(f.original,f.devices,f.entry)
        end
        function f.step(dt)
            f.e.tick(dt or 0.1)
            -- ModScriptDriver and the ship both tick once. Observe the guide
            -- that the native ShipController would actually invoke this frame.
            if f.ship.autopilotTarget and not f.skipNativeGuide then f.ship.autopilotTarget() end
        end
        function f.charge() for i=1,31 do f.step(1/60) end end
        function f.chargeAt(dt)
            for i=1,math.ceil(0.5/dt) do f.step(dt) end
        end
        return f
    end
    local f=fixture()
    local otherA={item={index=700},rules={}}
    local otherB={item={index=701},rules={}}
    local tierTwo={item={index=502},rules={}}
    local tierThree={item={index=503},rules={}}
    f.devices.devices={otherA,f.entry,otherB,tierThree,tierTwo}
    f.devices.Devices=f.devices.devices
    f.e.promote(f.devices)
    check(f.devices.Devices[1]==f.entry and f.devices.Devices[2]==tierTwo and f.devices.Devices[3]==tierThree,
        "ram device tiers move to the first three native menu, HUD and key slots")
    check(f.devices.Devices[4]==otherA and f.devices.Devices[5]==otherB,
        "promoting ram entries preserves the relative order of other devices")
    f.e.promote(f.devices)
    check(f.devices.Devices[1]==f.entry and f.devices.Devices[2]==tierTwo and f.devices.Devices[3]==tierThree,
        "repeated ship attachment promotion is idempotent")
    f=fixture()
    local valid=true
    for i=1,100 do valid=f.e.canFire(f.original,f.devices,f.entry) and valid end
    check(valid,"repeated native/UI CanFire probes can report a valid device")
    check(#f.messages==0,"repeated CanFire probes stay silent")
    check(f.priority==0 and f.ship.autopilotTarget==nil and f.ship.DriveMs==0,
        "availability probes never acquire priority or flight ownership")
    f.e.fire(f.original,f.devices,f.entry)
    check(f.priority==1 and f.e.state and f.e.state.phase=="charging",
        "only actual native Fire acquires the priority lease")
    check(#f.messages==0,"device activation does not show a premature calibration message")
    check(f.e.state and f.e.state.phase=="charging","native Fire enters calibration")
    check(f.ship.autopilotTarget==nil and f.ship.DriveMs==0 and f.model.Throttle==0.4,
        "calibration leaves native guidance, throttle and inertia alone")
    for i=1,4 do f.step(0.1) end
    check(f.e.state.phase=="charging" and f.ship.DriveMs==0,"half-second charge cannot start early")
    f.step(0.1)
    check(f.e.state.phase=="dashing","ready native collision begins dash")
    check(#f.messages==1 and f.messages[1]=="冲撞制导启动。",
        "dash start shows one concise guidance-start message before impact")
    check(f.ship.autopilotTarget~=nil,"native guide is installed only when the dash starts")
    near(f.e.turnScale(function(model) return model.TurnScale end,f.model),5.0,
        "ram guidance temporarily raises the heavy-hull native turn scale")
    near(f.ship.DriveMs,150,"normal target size does not throttle pursuit speed during a moderate frame")
    check(f.model.Throttle==1 and f.model.CruiseVisual==1,"native engine/boost look is reused")
    check(f.calls.Play==1,"owned Fire plays its original item shot sound once")
    check(f.nativeOriginal==0,"owned device never starts native Fusion Hook")
    check(f.priorityTarget==f.target and f.priorityTTL>0,"locked enemy receives collision priority lease")
    local aim=f.ship.autopilotTarget()
    check(aim.x==2500,"native guide callback returns cached aim")
    f.target.transform.position=v(5000); f.npc.velocity=v(100);f.step(0.1)
    near(f.ship.autopilotTarget().x,5600,"intercept prediction converts target m/s to world units with tighter midrange lead")
    f.target.transform.position=v(1000);f.step(0.1)
    near(f.ship.autopilotTarget().x,1200,"terminal guidance shortens prediction under 150 meters")
    f.model.FreeVelocity=v(f.ship.DriveMs/50)
    f.listener(f.target,280,50,100,2)
    check(f.e.state==nil and f.e.statistics.hits==1,"actual matching collision stops dash")
    check(f.ship.DriveMs==0 and f.ship.autopilotTarget==nil,"actual hit restores native flight ownership")
    near(f.model.Throttle,0.4,"old throttle restored")
    near(f.model.FreeVelocity.x,2,"only the native owned drive vector returns to old free velocity")
    check(f.rules.cooldown and f.rules.cancelled==1,"actual hit starts native device cooldown")
    check(f.cleared==f.target,"only the target priority is released")
    check(f.messages[#f.messages]=="冲撞命中 280 m/s；敌舰提交 100，实损未读取；玩家提交 50，实损未读取。",
        "ram hit does not pretend raw requests are measured health losses")
    near(f.e.turnScale(function(model) return model.TurnScale end,f.model),0.15,
        "native turn scale is restored as soon as the ram ends")
    f=fixture();f.begin();f.charge()
    f.listener(f.target,280,50,200,2,{total=50,shield=30,armor=10,hull=10},{total=120,shield=0,armor=20,hull=100})
    check(f.messages[#f.messages]=="冲撞命中 280 m/s；敌舰提交 200，实损 120（盾损 0／甲损 20／船体损失 100）；玩家提交 50，实损 50（盾损 30／甲损 10／船体损失 10）。",
        "ram notice separates actual native pool losses from submitted damage for both sides")
    f=fixture();f.devices.sfx={}
    function f.devices.sfx:PlayOneShot(clip,gain) f.soundGain=gain;f.soundClip=clip end
    f.begin()
    near(f.soundGain,0.2,"native booster sound uses original event-scale gain")
    check(f.soundClip~=nil and f.calls.PlayOneShot==1,"original booster clip plays on native device audio source")
    for tier,slot in ipairs({1,3,5}) do
        f=fixture(tier);f.fxMissing=true
        f.combatAudio={boosters={{id=71},{id=72},{id=73},{id=74},{id=195}}}
        f.devices.sfx={}
        function f.devices.sfx:PlayOneShot(clip,gain) f.soundGain=gain;f.soundClip=clip end
        f.begin()
        check(f.soundClip==f.combatAudio.boosters[slot],"stock native booster array uses correct one-based slot "..tier)
        near(f.soundGain,0.2,"native fallback uses original event gain "..tier)
        check(f.e.state~=nil and #f.warnings==0,"missing custom fx does not interrupt device "..tier)
    end
    f=fixture();f.fxMissing=true;f.combatAudio={boosters={}};f.begin()
    check(f.e.state~=nil and #f.warnings==0,"missing original clip remains an optional sound")
    for tier,speed in ipairs({360,450,540}) do
        f=fixture(tier);f.begin();f.chargeAt(1/60);f.step(1/60)
        near(f.ship.DriveMs,speed,"equipment tier reaches its baseline speed at 60 FPS "..tier)
    end
    f=fixture();f.ship.SpeedMetersPerSecond=600;f.target.transform.position=v(8000);f.begin();f.chargeAt(1/1000)
    near(f.ship.DriveMs,690,"existing fast booster speed is respected with bounded enhancement")
    f=fixture(3);f.model.TopSpeed=100;f.target.radius=100;f.begin();f.chargeAt(1/60);f.step(1/60)
    near(f.ship.DriveMs,900,"60 FPS movement remains inside the native sweep budget")
    f=fixture(3);f.model.TopSpeed=100;f.target.radius=100;f.begin();f.chargeAt(1/120);f.step(1/120)
    near(f.ship.DriveMs,1200,"extreme mod top speed still respects the equipment hard cap")
    f=fixture(3);f.begin();f.charge();f.target.transform.position=v(15000);f.npc.velocity=v(200);f.step(0.1)
    near(f.ship.autopilotTarget().x,18000,"far intercept lead is bounded to 0.75 seconds")
    f=fixture();f.ship.SpeedMetersPerSecond=901
    check(not f.e.canFire(f.original,f.devices,f.entry),"already faster than device cap asks pilot to slow down")
    check(f.e.state==nil and f.ship.DriveMs==0,"speed rejection has no flight takeover")
    f=fixture();f.dt=0
    local resumeFrameReady=true
    for i=1,100 do resumeFrameReady=f.e.canFire(f.original,f.devices,f.entry) and resumeFrameReady end
    check(resumeFrameReady,"zero-delta resume-frame CanFire probes can report an otherwise valid device")
    check(f.priority==0 and f.e.state==nil and #f.messages==0,
        "zero-delta CanFire probes stay silent and have no activation side effects")
    for _,dt in ipairs({0.5,-1,math.huge}) do
        f=fixture();f.dt=dt
        check(not f.e.canFire(f.original,f.devices,f.entry),"CanFire rejects invalid native frame time")
        check(f.priority==0 and f.e.state==nil,"frame-time probe has no priority side effects")
    end
    f=fixture();f.accepted=false;f.e.fire(f.original,f.devices,f.entry)
    check(f.e.state==nil and f.rules.cooldown and f.ship.DriveMs==0,
        "real Fire safely cancels when collision priority cannot be acquired")
    check(f.nativeOriginal==0,"priority failure never falls back to native Fusion Hook")
    for _,flag in ipairs({"friend","dead","phased","proof","invulnerable","inactive","player","noLock","wingman","forwarded"}) do
        f=fixture()
        if flag=="friend" then f.target.hostileToPlayer=false elseif flag=="dead" then f.target.Alive=false
        elseif flag=="phased" then f.target.phased=true elseif flag=="proof" then f.target.playerProof=true
        elseif flag=="invulnerable" then f.target.invulnerable=true elseif flag=="inactive" then f.target.isActiveAndEnabled=false
        elseif flag=="player" then f.target.isPlayer=true elseif flag=="noLock" then f.devices.weapons.LockTarget=nil
        elseif flag=="wingman" then f.npc.allowed=false else f.target.forwardTo={} end
        check(not f.e.canFire(f.original,f.devices,f.entry),"invalid target rejected: "..flag)
        check(f.priority==0 and f.ship.autopilotTarget==nil,"invalid target has no priority or guidance: "..flag)
    end
    f=fixture();f.target.isShip=false
    for i=1,10 do check(not f.e.canFire(f.original,f.devices,f.entry),"environment lock rejected during UI probe "..i) end
    check(#f.messages==0,"repeated unavailable probes do not flood the HUD")
    f.e.use(f.original,f.devices,0,false)
    check(f.messages[#f.messages]=="请先锁定一艘可攻击的敌舰；星门和空间站不能作为冲撞目标。",
        "actual activation explains that a gate cannot be rammed")
    for _,flag in ipairs({"notReady","disabled","menu","cruise","pilot","turret","autopilot","drive"}) do
        f=fixture()
        if flag=="notReady" then f.R.ready=false elseif flag=="disabled" then f.R.config.enabled=false
        elseif flag=="menu" then f.halted=true elseif flag=="cruise" then f.cruising=true
        elseif flag=="pilot" then f.player.allowed=false elseif flag=="turret" then f.ship.steeringLocked=true
        elseif flag=="autopilot" then f.ship.autopilotTarget=function() return v() end else f.ship.DriveMs=500 end
        check(not f.e.canFire(f.original,f.devices,f.entry),"blocked flight rejects activation: "..flag)
        check(f.e.state==nil,"blocked flight has no ability state: "..flag)
    end
    f=fixture();f.target.transform.position=v(20)
    check(f.e.canFire(f.original,f.devices,f.entry),"close target inside the advertised range does not need a minimum run-up")
    f=fixture();f.ship.SpeedMetersPerSecond=600;f.target.transform.position=v(300)
    check(f.e.canFire(f.original,f.devices,f.entry),"existing movement no longer imposes a hidden calibration run-up limit")
    check(f.ship.autopilotTarget==nil and f.model.Throttle==0.4,"close-range availability probe preserves manual control")
    f=fixture();f.ship.SpeedMetersPerSecond=0;f.target.transform.position=v(80);f.npc.velocity=v(-200)
    check(f.e.canFire(f.original,f.devices,f.entry),"an approaching target can be engaged without reserved run-up")
    f=fixture();f.target.transform.position=v(17000)
    check(not f.e.canFire(f.original,f.devices,f.entry),"800 m tier rejects target beyond its 16000 world-unit range")
    f=fixture(2);f.target.transform.position=v(23500)
    check(f.e.canFire(f.original,f.devices,f.entry),"1200 m tier range converts to 24000 world units")
    f=fixture(3);f.target.transform.position=v(31500)
    check(f.e.canFire(f.original,f.devices,f.entry),"1600 m tier range converts to 32000 world units")
    f=fixture();f.target.transform.position=v(15000)
    check(f.e.canFire(f.original,f.devices,f.entry),"800 m tier remains usable near its advertised outer range")
    f=fixture();f.target.transform.position=v(3000);f.hull={center=v(),half=v(600,600,600)}
    check(f.e.canFire(f.original,f.devices,f.entry),"large mod ship uses hull-edge reach rather than centre distance")
    f=fixture();f.ready=false;f.begin();for i=1,5 do f.step(0.1) end
    check(f.e.state.phase=="charging" and f.ship.DriveMs==0,"priority qualification warm-up precedes dash")
    for i=1,8 do f.step(0.1) end
    check(f.e.state==nil and f.rules.cooldown,"missing collision qualification cancels after bounded calibration")
    f=fixture();f.begin();f.step(0)
    check(f.e.state.elapsed==0 and f.ship.DriveMs==0,"pause freezes calibration")
    f.step(0.5)
    check(f.e.state==nil and f.rules.cooldown,"stalled frame cancels instead of a teleport-sized move")
    f=fixture();f.begin();f.step(0.25);f.step(0.25)
    near(f.ship.DriveMs,(300*0.05)/0.25,"a long frame caps movement to the native 300-world-unit sweep budget")
    f.e.use(f.original,f.devices,0,false)
    check(f.e.state==nil and f.rules.cooldown and f.ship.DriveMs==0,"second native device press manually cancels")
    check(f.nativeOriginal==0,"manual cancellation is not passed through native unavailable Use")
    f=fixture();f.dt=0
    f.e.use(f.original,f.devices,0,false)
    check(f.nativeOriginal==0 and f.priority==0 and f.e.state==nil,
        "resume-frame menu activation waits without acquiring priority or calling native Use with a stale zero delta")
    f.dt=1/60;f.step(1/60)
    check(f.nativeOriginal==1,"deferred menu activation re-enters the hooked Use once on the first live frame")
    f.step(1/60)
    check(f.nativeOriginal==1,"deferred menu activation is consumed after one native Use call")
    f=fixture();f.dt=0;f.timeScale=0
    f.e.use(f.original,f.devices,0,false)
    local pausedCalls=f.nativeOriginal
    f.dt=1/60;f.timeScale=1;f.step(1/60)
    check(f.nativeOriginal==pausedCalls,"a genuinely paused Use is not queued for a later frame")
    f=fixture();f.dt=0
    f.e.use(f.original,f.devices,0,false)
    local resetCalls=f.nativeOriginal
    f.e.reset();f.dt=1/60;f.step(1/60)
    check(f.nativeOriginal==resetCalls,"reset discards a pending menu activation")
    f=fixture();f.dt=0
    f.e.use(f.original,f.devices,0,false)
    local staleCalls=f.nativeOriginal
    f.devices.Devices[1]={item={index=777},rules={}}
    f.devices.Devices[2]=f.entry
    f.dt=1/60;f.step(1/60)
    check(f.nativeOriginal==staleCalls,"moving the mounted device out of the requested slot drops deferred activation")
    f=fixture(3);f.factor=4;f.ship.impairment=2;f.target.radius=100;f.begin();f.step(0.25)
    check(f.e.state and f.e.state.phase=="dashing","native device clock drives calibration under time extender")
    check(f.ship.DriveMs*0.25*4*2/0.05<=300+1e-6,"effective native movement clock bounds the world-space step")
    f=fixture();f.begin();f.charge();f.ready=false;f.step(1/60)
    check(f.e.state==nil and f.rules.cooldown,"collision mode or qualification change stops an active dash")
    f=fixture();f.begin();f.charge();f.ship.impairment=0;f.step(1/60)
    check(f.e.state==nil and f.rules.cooldown,"invalid movement impairment cannot retain the drive")
    f=fixture();f.begin();f.step(0.25);f.step(0.25);f.devices.weapons.LockTarget={id=9};f.step(0.1)
    check(f.e.state==nil and f.rules.cooldown,"lock changes stop pursuit without retargeting")
    f=fixture();f.begin();f.step(0.25);f.step(0.25);f.ship.DriveMs=777
    local otherGuide=function() return v(90) end;f.ship.autopilotTarget=otherGuide;f.model.FreeVelocity=v(50,20)
    f.step(0.1)
    check(f.e.state==nil and f.ship.DriveMs==777 and f.ship.autopilotTarget==otherGuide,"foreign drive/guide ownership survives cancellation")
    near(f.model.FreeVelocity.y,20,"foreign free velocity is preserved")
    f=fixture();f.begin();f.step(0.25);f.step(0.25)
    local otherModel={TurnScale=0.2}
    near(f.e.turnScale(function(model) return model.TurnScale end,otherModel),0.2,
        "ram turn boost never changes another flight model")
    near(f.e.turnScale(function(model) return model.TurnScale end,f.model),5.0,
        "ram turn boost stays active only for its own ship")
    f=fixture();f.begin();f.charge()
    local foreignGuide=function() return v(800,100) end
    f.ship.autopilotTarget=foreignGuide
    f.step(1/60);f.step(1/60);f.step(1/60)
    check(f.e.state==nil and f.ship.DriveMs==0,"guide-only takeover drops the owned drive after missed native callbacks")
    check(f.ship.autopilotTarget==foreignGuide and f.rules.cooldown,"guide-only takeover preserves foreign steering and starts cooldown")
    f=fixture();f.begin();f.charge();f.skipNativeGuide=true
    f.step(0);f.step(0)
    check(f.e.state~=nil,"pause cannot count missing native guide callbacks")
    f=fixture();f.begin();f.listener(f.target,100,1,1,2)
    check(f.e.state==nil and f.e.statistics.hits==0 and f.ship.autopilotTarget==nil,
        "natural contact during calibration cancels without claiming a dash hit")
    f=fixture();f.begin();f.step(0.25);f.step(0.25);f.model.FreeVelocity=v(9,8,7);f.e.reset()
    check(f.ship.DriveMs==0 and f.ship.autopilotTarget==nil and f.rules.cooldown,"scene/reset cancels native run and releases controls")
    near(f.model.FreeVelocity.y,8,"reset does not overwrite another supplied velocity")
    f=fixture();f.begin();f.step(0.25);f.step(0.25);f.listener({id=3},100,1,1,3)
    check(f.e.state~=nil and f.e.statistics.hits==0,"unrelated collision does not count as locked-target impact")
    f=fixture();f.hookError=true;f.e.fire(f.original,f.devices,f.entry);f.charge()
    check(f.e.state==nil and f.rules.cooldown and #f.warnings==1,"native hook failure safely cancels owned rules")
    check(f.nativeOriginal==0,"owned Fire failure never falls back to Fusion Hook")
    f=fixture();f.begin();f.model.Throttle=0.8;f.model.FreeVelocity=v(4)
    f.charge();f.model.FreeVelocity=v(f.ship.DriveMs/50);f.e.reset()
    near(f.model.Throttle,0.8,"control snapshots use pilot throttle at dash takeover, not activation")
    near(f.model.FreeVelocity.x,4,"control snapshots use current native inertia after calibration")
    f=fixture();f.begin();f.ship.SpeedMetersPerSecond=400;f.chargeAt(1/1000)
    near(f.ship.DriveMs,460,"native acceleration during calibration is respected at dash takeover")
    f=fixture();f.begin();local calibrationGuide=function() return v(900) end
    f.ship.autopilotTarget=calibrationGuide;f.charge()
    check(f.e.state==nil and f.ship.autopilotTarget==calibrationGuide and f.ship.DriveMs==0,
        "foreign navigation begun during calibration is never wrapped or overwritten")
    f=fixture();f.begin();f.step(0.25);f.step(0.25);f.setError="DriveMs";f.e.reset()
    check(f.e.pendingRestore~=nil,"failed ownership restore is retained for retry")
    f.setError=nil;f.step(0.1)
    check(f.e.pendingRestore==nil and f.ship.DriveMs==0,"restore retry completes before new ability work")
    f=fixture();f.begin();f.charge();f.R.clearPriority=function() error("lease error") end
    f.e.reset()
    check(f.ship.DriveMs==0 and f.ship.autopilotTarget==nil and f.e.state==nil,"lease cleanup error cannot skip restoring native flight")
    check(#f.warnings==1,"lease cleanup error is diagnosed after restoration")
    f=fixture();local before=f.fields
    for i=1,1000 do f.e.tick(1/60) end
    check(f.fields==before and f.priority==0 and next(f.calls)==nil,"idle equipment performs no game lookup, priority refresh or native calls")
    local other={item={index=777},rules={}}
    check(f.e.canFire(f.original,f.devices,other)=="native","ordinary device CanFire preserved")
    check(f.e.fire(f.original,f.devices,other)=="native","ordinary device Fire preserved")
    check(f.e.ending(f.original,f.devices,other)=="native","ordinary device End preserved")
    check(f.e.use(f.original,f.devices,0,false)=="native","native Use preserved while our gear is idle")
    check(f.nativeOriginal==4,"ordinary hooks call originals once")
    return {checks=count}
end
