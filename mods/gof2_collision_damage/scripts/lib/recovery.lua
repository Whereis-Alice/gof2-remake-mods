-- Response to a confirmed guided strike only. n points from pilot to target.
-- Units here are metres, seconds and m/s. No displacement or HP writes.
local M={}
local function finite(x) return type(x)=="number" and x==x and math.abs(x)<math.huge end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function vector(v)
    return v and finite(v.x) and finite(v.y) and finite(v.z)
end

function M.response(v,n,loss)
    if not vector(v) or not vector(n) or not finite(loss) or loss<=0 then return nil end
    if math.abs(dot(n,n)-1)>0.002 then return nil end
    -- Vent the closing component instead of driving back into the hull.
    -- A heavy hull loses less normal speed under the existing mass model.
    local into=dot(v,n)
    local tangent={x=v.x-n.x*into,y=v.y-n.y*into,z=v.z-n.z*into}
    local carry=math.min(0.42,135/math.max(1,math.sqrt(dot(tangent,tangent))))
    local bounce=math.min(44,loss*0.18)
    return {
        velocity={x=tangent.x*carry-n.x*bounce,y=tangent.y*carry-n.y*bounce,z=tangent.z*carry-n.z*bounce},
        duration=0.34+0.24*math.min(1,loss/260)
    }
end

-- Integral of 1 - smoothstep. Averaging the weight over the flight step
-- keeps the same total carry at 30/60/120 fps, including the final frame.
local function integral(t)
    t=math.min(1,t)
    return t-t*t*t+0.5*t*t*t*t
end
function M.weight(time,dt,duration)
    if dt<=0 or time>=duration then return 0 end
    return math.max(0,math.min(1,(integral((time+dt)/duration)-integral(time/duration))*duration/dt))
end

-- Classic flight discards free velocity on every Step. Blend only the
-- two scalar movement results for this model, only for the recoil window.
-- DriveMs, the autopilot and throttle are already back under native control.
function M.new(game,A)
    local Q={}
    local field=A.field
    local function warn(key,msg)
        if A.warn then A.warn("ram-recovery-"..key,"冲撞余速已交还原生飞行："..tostring(msg)) end
    end
    function Q.pilotControl(ship)
        return field(ship,"DriveMs",0)==0 and field(ship,"autopilotTarget")==nil
            and not field(ship,"externalControl",false) and not field(ship,"inputLocked",false)
            and not field(ship,"steeringLocked",false) and not field(field(ship,"Maneuver"),"Active",false)
            and not field("GoF2Remake.Flight.Navigation","Cruising",false)
            and not field("GoF2Remake.Flight.Navigation","InputHalted",false)
    end
    local function owns(c)
        local ship,model=c.ship,c.model
        return field(ship,"Model")==model and not field(model,"FreeFlight",false)
            and not field(model,"Braking",false) and field(model,"Throttle")==c.throttle
            and not (field(model,"IsBoosting",false) and not c.boost)
            and Q.pilotControl(ship)
    end
    function Q.clear()
        local c=Q.active
        Q.active=nil
        if not c then return end
        for _,handle in ipairs(c.handles) do
            local ok,err=pcall(game.off,handle)
            if not ok then ok,err=pcall(game.off,handle) end
            if not ok then warn("off",err) end
        end
    end
    function Q.tick(dt,allow)
        local c=Q.active
        if not c or dt==0 then return end
        -- A native movement step might be skipped by a cutscene or a
        -- replacement flight model. Never defer recoil to a later flight.
        if c.finished or c.elapsed>=c.duration or not finite(dt) or dt<0 or dt>0.25
            or not allow(c.player) or not owns(c) then Q.clear();return end
        if c.elapsed==c.observed then c.missed=c.missed+1 else c.missed=0 end
        c.observed=c.elapsed
        if c.missed>=2 then Q.clear() end
    end
    local function advance(c,base,ms)
        c.strafe=0
        if not finite(ms) or ms<=0 or c.elapsed>=c.duration then return base end
        if not owns(c) then c.finished=true;return base end
        local dt=ms/1000
        local f=field(c.player.transform,"forward")
        local right=field(c.player.transform,"right")
        if not vector(f) then c.finished=true;return base end
        local w=M.weight(c.elapsed,dt,c.duration)
        c.elapsed=c.elapsed+dt
        if vector(right) then
            c.strafe=dot(c.velocity,right)*w*ms/c.units*field(c.ship,"WebFactor",1)
        end
        return base*(1-w)+dot(c.velocity,f)*w/c.units
    end
    function Q.begin(s,units)
        Q.clear()
        local c=s.response
        if not c or s.freeFlight or not finite(units) or units<=0 then return end
        c.ship=s.ship;c.model=s.model;c.player=s.player;c.units=units*1000
        c.boost=field(c.model,"IsBoosting",false);c.throttle=field(c.model,"Throttle")
        c.elapsed=0;c.missed=0;c.observed=-1;c.strafe=0;c.handles={}
        if not owns(c) then return end
        Q.active=c
        local function patch(name,fn)
            local handle=game.patch("GoF2Remake.Flight.FlightModel",name,fn)
            if handle==nil then error(name.." unavailable") end
            c.handles[#c.handles+1]=handle
        end
        local ok,err=pcall(function()
            patch("StepMoveSpeed",function(original,model,ms)
                local base=original(model,ms)
                if Q.active~=c or c.finished or model~=c.model then return base end
                local valid,speed=pcall(advance,c,base,ms)
                if valid then return speed end
                c.finished=true;c.strafe=0;warn("step",speed)
                return base
            end)
            patch("StepStrafe",function(original,model,ms)
                local base=original(model,ms)
                if Q.active~=c or c.finished or model~=c.model or ms<=0 then return base end
                local side=c.strafe
                c.strafe=0
                return base+side
            end)
        end)
        if not ok then Q.clear();warn("patch",err) end
    end
    return Q
end
return M
