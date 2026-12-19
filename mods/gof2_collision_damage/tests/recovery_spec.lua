-- Exact flight scalars used by ShipController after a *confirmed* hit.
return function(Recovery)
    local checks=0
    local function check(ok,message) checks=checks+1;assert(ok,message) end
    local function near(a,b,message)
        check(math.abs(a-b)<1e-6,message.." ("..tostring(a).." vs "..tostring(b)..")")
    end
    local fresh,v=require("tests.equipment_fixture")(require("lib.ram_equipment"),check)
    local pr={total=100,hull=0,armor=40,shield=60}
    local er={total=100,hull=90,armor=10,shield=0}

    local r=Recovery.response(v(360),v(1),180)
    near(r.velocity.x,-32.4,"head-on response vents closure and recoils")
    near(r.velocity.y,0,"no artificial lateral drift")
    near(r.duration,.34+.24*180/260,"longer recovery with greater pilot speed loss")
    local light=Recovery.response(v(360,125,-40),v(1),50)
    near(light.velocity.x,-9,"smaller loss gives a softer kick")
    near(light.velocity.y,52.5,"preserve 42% of tangential speed")
    near(light.velocity.z,-16.8,"preserve vertical momentum")
    local fast=Recovery.response(v(1200,600,800),v(1),1000)
    near(fast.velocity.x,-44,"high impulse recoil cap")
    near(fast.velocity.y,81,"tangential cap preserves direction")
    near(fast.velocity.z,108,"combined tangent is limited to 135 m/s")
    near(fast.duration,.58,"bounded recovery duration")
    check(not Recovery.response(nil,v(1),180) and not Recovery.response(v(360),nil,180),"unknown velocity/normal cannot create an impulse")
    check(not Recovery.response(v(0/0),v(1),180) and not Recovery.response(v(1),v(0),180),"reject nonfinite velocity and invalid normal")
    check(not Recovery.response(v(360),v(1),0) and not Recovery.response(v(360),v(1),math.huge),"reject invalid speed loss")
    near(Recovery.weight(r.duration,0.1,r.duration),0,"no carry past the window")
    near(Recovery.weight(0,0,r.duration),0,"paused frames cannot move")
    near(Recovery.weight(0,r.duration*2,r.duration),.25,"average even across a long final frame")

    local function fixture(free,tier)
        local f=fresh(tier)
        f.model.FreeFlight=free or false
        f.ship.transform.right=v(0,1)
        local off=f.game.off
        f.patches={};f.removed=0;f.installed=0
        function f.game.patch(class,name,fn)
            check(class=="GoF2Remake.Flight.FlightModel","only patches FlightModel")
            check(name=="StepMoveSpeed" or name=="StepStrafe","only patches the two scalar steps")
            if f.block==name then error("missing "..name) end
            if f.noHandle==name then return nil end
            check(not f.patches[name],"no duplicate recovery handlers")
            f.patches[name]=fn;f.installed=f.installed+1
            return {name=name}
        end
        function f.game.off(handle)
            if not handle.name then return off(handle) end
            check(f.patches[handle.name],"each patch is released once")
            f.patches[handle.name]=nil
            f.removed=f.removed+1
            return true
        end
        function f.hit(n,velocity,loss,id)
            f.listener(f.target,360,100,100,id or 2,pr,er,n or v(1),velocity or v(360),loss or 180)
        end
        function f.launch()
            f.begin();f.charge()
            check(f.e.state and f.e.state.phase=="dashing","entered guided flight")
        end
        function f.move(dt,model,base,side)
            local ms=dt*1000
            local function call(name,value)
                local count=0
                local function original(o,t)
                    count=count+1
                    assert(o==(model or f.model) and t==ms,"unchanged native method arguments")
                    return value
                end
                local fn=f.patches[name]
                local result
                if fn then result=fn(original,model or f.model,ms) else result=original(model or f.model,ms) end
                assert(count==1,"movement method invoked exactly once")
                return result
            end
            -- ShipController multiplies speed by dtMs and WebFactor, but
            -- StepStrafe already returns units of displacement.
            return call("StepMoveSpeed",base or .8)*ms*.05*(f.ship.WebFactor or 1),
                call("StepStrafe",side or 0)*.05
        end
        return f
    end
    for _,fps in ipairs({30,60,120}) do
        local f=fixture()
        f.launch()
        check(f.installed==0,"no movement patch during propulsion")
        f.hit(v(1),v(360,100))
        check(f.e.status().phase=="recovery" and f.installed==2,"temporary recovery window")
        check(f.rules.cooldown and f.rules.cancelled==1 and f.clears==1,"cooldown and lease release do not wait for recoil")
        check(f.ship.DriveMs==0 and f.ship.autopilotTarget==nil and f.model.Throttle==.4,"guided controls already released")
        local dt=1/fps
        local otherX,otherY=f.move(dt,{},2,7)
        near(otherX,100*dt,"other model keeps its native speed")
        near(otherY,.35,"other model keeps its native strafe")
        local x,y=0,0
        for i=1,fps do
            f.step(dt)
            local dx,dy=f.move(dt,nil,.8,2)
            if i==1 then check(dx<0 and dy>.1,"first frame rolls back with sideways carry") end
            x=x+dx;y=y+dy-.1
        end
        near(x,40+(-32.4-40)*r.duration*.5,"same forward integral at "..fps.." fps")
        near(y,42*r.duration*.5,"carry added to native strafe at "..fps.." fps")
        check(f.e.status().phase=="idle" and f.removed==2 and not next(f.patches),"all scalar handlers released")
        check(f.rules.cancelled==1 and f.hookOff==1 and #f.warnings==0,"no duplicate stop during recovery")
    end

    local f=fixture();f.ship.WebFactor=.25;f.launch();f.hit(v(.8,-.6),v(360),180)
    local dx,dy=f.move(.01)
    local w=Recovery.weight(0,.01,r.duration)
    near(dx,((360*.36*.42-32.4*.8)*w+40*(1-w))*.0025,"oblique incidence keeps forward coast with web")
    near(dy,(360*.48*.42+32.4*.6)*w*.0025,"web scales drift once")
    local residue=f.patches.StepStrafe(function() return 0 end,f.model,10)
    near(residue,0,"one native strafe consumes one carry")
    f.e.reset();f.e.reset()
    check(f.removed==2 and not next(f.patches),"scene exit is idempotent")

    local cancel={
        function(c) c.model.Braking=true end,
        function(c) c.model.Throttle=.2 end,
        function(c) c.model.IsBoosting=true end,
        function(c) c.ship.Model={} end,
        function(c) c.ship.autopilotTarget=function() end end,
        function(c) c.ship.DriveMs=60 end,
        function(c) c.ship.externalControl=true end,
        function(c) c.ship.inputLocked=true end,
        function(c) c.ship.steeringLocked=true end,
        function(c) c.ship.Maneuver={Active=true} end,
        function(c) c.model.FreeFlight=true end,
        function(c) c.cruising=true end,
        function(c) c.halted=true end,
        function(c) c.active=false end,
        function(c) c.player.allowed=false end,
        function(c) c.R.config.enabled=false end,
    }
    for i,change in ipairs(cancel) do
        f=fixture();f.launch();f.hit();change(f);f.step(.016)
        check(f.removed==2 and not next(f.patches) and f.e.status().phase=="idle","release on input, controller or context change "..i)
    end
    f=fixture();f.launch();f.hit();f.model.Braking=true
    dx,dy=f.move(.01,nil,0,2)
    near(dx,0,"brake set after update wins before movement");near(dy,.1,"no drift under braking")
    f.step(.01);check(f.removed==2,"release after a mid-frame takeover")
    f=fixture();f.launch();f.hit();f.step(0);f.step(0);f.step(0)
    check(f.e.status().phase=="recovery","pause freezes the recovery window")
    dx,dy=f.move(0)
    near(dx,0,"pause has no movement")
    f.step(.016);dx=f.move(.016)
    check(dx<0,"resume applies the first recovery frame")
    f.step(.26);check(f.removed==2,"a long stall drops residual carry")
    f=fixture();f.launch();f.hit()
    for i=1,3 do f.step(.02) end
    check(f.removed==2,"skipped native steps do not defer carry to later flights")
    f=fixture();f.launch();f.hit();f.hit(nil,nil,nil,3)
    check(f.removed==2,"a new collision releases old carry")
    f=fixture();f.launch();f.hit(nil,nil,nil,3)
    check(f.e.status().phase=="dashing" and f.installed==0,"wrong enemy cannot start recoil")
    f.e.use(f.original,f.devices,0,false)
    check(f.installed==0,"user cancellation is not a hit")
    f=fixture();f.begin();f.hit()
    check(f.installed==0 and f.rules.cooldown,"charge contact never owns flight")
    f=fixture();f.launch();f.devices.weapons.LockTarget=nil;f.step(.016)
    check(f.installed==0 and f.e.status().phase=="idle","lost lock never starts recoil")
    f=fixture();f.launch();f.ship.DriveMs=90;f.hit()
    check(f.installed==0 and f.ship.DriveMs==90,"leave a foreign drive alone")
    f=fixture();f.launch();f.model.Throttle=.1;f.hit()
    check(f.installed==0 and f.model.Throttle==.1,"pilot throttle change suppresses recoil")

    for _,name in ipairs({"StepMoveSpeed","StepStrafe"}) do
        f=fixture();f.block=name;f.launch();f.hit()
        check(f.removed==f.installed and not next(f.patches),"partial patch rollback "..name)
        check(f.rules.cooldown and f.ship.DriveMs==0 and f.ship.autopilotTarget==nil and #f.warnings==1,"failure cannot block control release")
    end
    f=fixture();f.noHandle="StepStrafe";f.launch();f.hit()
    check(f.removed==1 and not next(f.patches),"missing handle also rolls back")
    f=fixture();f.launch();f.hit()
    local off=f.game.off
    local fault=true
    function f.game.off(h)
        if fault then fault=false;error("transient detach error") end
        return off(h)
    end
    f.e.reset()
    check(f.removed==2 and not next(f.patches),"transient removal failure does not leave a patch")
    f=fixture();f.launch();f.hit();f.player.transform.right={x="bad"}
    dx,dy=f.move(.01);near(dy,0,"broken lateral projection cannot corrupt native strafe")
    f.player.transform.forward=nil;dx,dy=f.move(.01);near(dx,.4,"missing direction preserves native movement")
    f.step(.01);check(f.removed==2,"invalid projection ends recovery")

    f=fixture(true,3);f.launch()
    f.model.FreeVelocity=v(f.ship.DriveMs/50)
    f.hit(v(1),v(540,100,-25),180)
    near(f.model.FreeVelocity.x,-32.4/50,"free-flight recoil uses units per millisecond")
    near(f.model.FreeVelocity.y,42/50,"free lateral velocity")
    near(f.model.FreeVelocity.z,-10.5/50,"free vertical velocity")
    check(f.installed==0 and f.rules.cooldown and not f.ship.autopilotTarget,"native dampeners take over without classic patches")
    f.model.FreeVelocity=v(9);f.step(.1);f.e.reset()
    near(f.model.FreeVelocity.x,9,"no repeated free-flight writes")
    f=fixture(true);f.launch();f.model.FreeVelocity=v(3,4,5);f.hit()
    near(f.model.FreeVelocity.z,5,"foreign free velocity survives")
    f=fixture(true);f.launch();f.model.FreeVelocity=v(f.ship.DriveMs/50);f.e.use(f.original,f.devices,0,false)
    near(f.model.FreeVelocity.x,2,"cancellation restores pre-dash free velocity")
    f=fixture(true);f.launch();f.model.FreeVelocity=v(f.ship.DriveMs/50);f.ship.externalControl=true;f.hit()
    near(f.model.FreeVelocity.x,2,"external control prevents any new recoil")
    for _,changed in ipairs({false,true}) do
        f=fixture(true);f.launch();f.model.FreeVelocity=v(f.ship.DriveMs/50)
        f.setError="FreeVelocity";f.hit()
        check(f.e.pendingRestore and f.ship.DriveMs==0 and f.rules.cooldown,"free vector failure leaves drive and cooldown safe")
        f.setError=nil
        if changed then f.model.FreeVelocity=v(51) end
        f.step(.01)
        check(not f.e.pendingRestore,"retry completes after restoring drive")
        near(f.model.FreeVelocity.x,changed and 51 or 2,"retry only reclaims the owned drive vector")
    end
    return checks
end
