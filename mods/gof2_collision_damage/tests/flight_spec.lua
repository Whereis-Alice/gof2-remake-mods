-- The *real* equipment Lua drives a small ShipController motion fixture.
-- This is a swept centre-distance measurement, not a Unity hull or hit test.
return function(Equipment,baseline)
    local checks=0
    local function check(ok,msg) checks=checks+1;assert(ok,msg) end
    local fixture,v=require("tests.equipment_fixture")(Equipment,check)
    local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
    local function sub(a,b) return v(a.x-b.x,a.y-b.y,a.z-b.z) end
    local function shift(a,b,k) return v(a.x+b.x*k,a.y+b.y*k,a.z+b.z*k) end
    local function len(a) return math.sqrt(dot(a,a)) end
    local function unit(a)
        local n=len(a)
        if n>1e-7 then return v(a.x/n,a.y/n,a.z/n) end
        return v()
    end
    local function approach(r0,r1)
        local move=sub(r1,r0)
        local q=math.max(0,math.min(1,-dot(r0,move)/math.max(dot(move,move),1e-12)))
        return len(shift(r0,move,q)),q
    end
    local scenarios={
        {"head_on",v(1100,0,0),v(-150,0,0)},
        {"crossing",v(650,-320,0),v(0,230,0)},
        {"pursuit",v(850,0,0),v(170,0,0)},
        {"close",v(145,0,85),v(-50,0,-10)},
        {"aft",v(-340,0,0),v(0,0,0)},
        {"vertical",v(450,470,150),v(12,-65,160)},
        {"fast",v(860,0,-550),v(0,0,310)},
        {"weave",v(920,40,-130),function(t) return v(20,75*math.sin(t*2.3),160*math.cos(t*1.7)) end},
        {"turn",v(725,0,-50),function(t) return v(-90,125*math.sin(t*1.6),125*math.cos(t*1.6)) end},
        {"oblique",v(-125,60,265),v(-40,0,-85)},
    }
    local results={}
    local function simulate(scenario,tier,fps,variable,record)
        local f=fixture(tier)
        local name,start,course=scenario[1],scenario[2],scenario[3]
        local ship,enemy=f.ship.transform,f.target.transform
        enemy.position=start
        f.ship.stats={handling=80,handlingUpgrades=1}
        f.ship.SpeedMetersPerSecond=60
        local base=math.min(4,f.ship.stats.handling/100+0.2*f.ship.stats.handlingUpgrades+2.7)
        local elapsed,closest,bestTime,ticks=0,1e9,0,0
        local key=name.."/"..tier.."/"..fps
        local trace=record and {} or nil
        f.begin()
        while f.e.state and elapsed<10 do
            ticks=ticks+1
            local dt=variable and 1/({30,60,45,120,60,24,90})[1+ticks%7] or 1/fps
            f.dt=dt
            local velocity=type(course)=="function" and course(elapsed) or course
            f.npc.velocity=velocity
            local before=sub(enemy.position,ship.position)
            ship.right=unit(v(ship.forward.z,0,-ship.forward.x))
            f.e.tick(dt)
            local speed=60
            if f.ship.autopilotTarget then
                -- Same blend, order and step as ShipController.Update.
                local scale=f.e.turnScale(function(model) return model.TurnScale end,f.model)
                local a=dt*1000*base*scale/4096
                local to=unit(sub(f.ship.autopilotTarget(),ship.position))
                local forward=unit(shift(ship.forward,sub(to,ship.forward),a))
                if len(forward)>0 then ship.forward=forward end
                speed=f.ship.DriveMs
            end
            ship.position=shift(ship.position,ship.forward,speed*dt)
            enemy.position=shift(enemy.position,velocity,dt)
            if trace then trace[#trace+1]={elapsed,ship.position.x,ship.position.y,ship.position.z,
                enemy.position.x,enemy.position.y,enemy.position.z,speed} end
            local distance,q=approach(before,sub(enemy.position,ship.position))
            if distance<closest then closest=distance;bestTime=elapsed+dt*q end
            if distance<=4 then break end
            elapsed=elapsed+dt
        end
        local row={name=name,tier=tier,fps=fps,distance=closest,time=bestTime,hit=closest<=4,trace=trace}
        results[#results+1]=row
        if not baseline then
            check(#f.warnings==0,key.." emitted a script warning")
            check(row.hit,key.." missed 4 m corridor by centre distance "..closest)
            check(bestTime<8,key.." took too long to intercept "..bestTime)
        end
    end
    for _,scenario in ipairs(scenarios) do
        for tier=1,3 do
            for _,fps in ipairs({30,60,120}) do simulate(scenario,tier,fps,false,tier==2 and fps==60) end
        end
    end
    if not baseline then
        for _,scenario in ipairs(scenarios) do simulate(scenario,2,0,true,false) end
    end
    return {checks=checks,results=results}
end
