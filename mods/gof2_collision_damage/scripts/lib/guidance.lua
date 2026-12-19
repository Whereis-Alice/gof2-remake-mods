-- All positions here are metres, all velocities m/s. The only conversion
-- from raw FlightModel units is made by the equipment adapter for TopSpeed.
local G={}
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs
local function add(a,b) return {x=a.x+b.x,y=a.y+b.y,z=a.z+b.z} end
local function sub(a,b) return {x=a.x-b.x,y=a.y-b.y,z=a.z-b.z} end
local function mul(a,k) return {x=a.x*k,y=a.y*k,z=a.z*k} end
local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function length(v) return sqrt(dot(v,v)) end
local function clamp(n,lo,hi) return max(lo,min(n,hi)) end
local function unit(v)
    local l=length(v)
    if l>1e-7 then return mul(v,1/l) end
end

-- Solve |r + vt| = speed*t. Use the conjugate for the small root
-- (near equal speeds, the direct quadratic formula loses precision).
function G.timeToIntercept(r,v,speed)
    local c=dot(r,r)
    if c<1e-10 then return 0 end
    local a,b=dot(v,v)-speed*speed,dot(r,v)
    local d=b*b-a*c
    if d<0 then return nil end
    local h=sqrt(d)
    if b<0 then return c/(h-b) end
    if a<0 then return -(h+b)/a end
end

local function side(f,dir,preferred)
    local axis=unit(sub(dir,mul(f,dot(f,dir))))
    if axis then return axis end
    -- A perfectly antiparallel target supplies no turn plane. Start a
    -- bank along the ship's right axis instead of commanding a zero turn.
    if preferred then
        axis=unit(sub(preferred,mul(f,dot(f,preferred))))
        if axis then return axis end
    end
    return abs(f.x)<0.8 and unit({x=0,y=f.z,z=-f.y}) or unit({x=-f.z,y=0,z=f.x})
end

-- Invert ShipController's normalized linear interpolation. We send a
-- direction through its existing autopilot delegate, never a rotation.
-- keep a <= .78 even on a slow frame, since a > 1 overshoots the command.
function G.solve(p,target,velocity,forward,right,wanted,dt,moveDt,web,base,rate,enhanced)
    local r=sub(target,p)
    local sweepLimit=299/(moveDt*max(web,1))
    local drive=min(wanted,sweepLimit)
    local worldSpeed=max(1,drive*moveDt*web/dt)
    local distance=length(r)
    local t=G.timeToIntercept(r,velocity,worldSpeed)
    if not t then
        -- An escaping target may be faster than this ship. Aim a little
        -- ahead, then re-evaluate on the next real position sample.
        t=min(0.75,distance/worldSpeed)
    end
    -- Limit speculative lead for a distant manoeuvring target. No
    -- threshold at short range and no minimum lead beyond the contact.
    if t>4 then t=4+4*(t-4)/t end
    local offset=add(r,mul(velocity,t))
    local intercept=add(p,offset)
    local f=unit(forward)
    if not f then return intercept,drive,1,intercept,t end
    local dir=unit(offset) or unit(r) or f
    local cosine=clamp(dot(f,dir),-1,1)
    local angle=math.acos(cosine)
    local scale=min(8.5,0.78*4.096/(base*moveDt))
    local a=moveDt*base*scale/4.096
    local step=min(angle,rate*moveDt*(0.80+0.05*base),1.22)
    local command=angle
    if enhanced then
        if a<0.5 then step=min(step,math.asin(min(1,0.995*a/(1-a)))) end
        command=step+math.asin(clamp(math.sin(step)*(1-a)/a,-1,1))
    else
        -- No TurnScale patch. Keep using native steering, including an
        -- off-axis command to escape the antiparallel singularity.
        command=min(command,2.18)
        step=0
    end
    local heading=f
    if angle>1e-7 then
        local lateral=side(f,dir,right)
        heading=add(mul(f,math.cos(command)),mul(lateral,math.sin(command)))
    end
    -- Turning tightly at full thrust spends the run circling a small ship.
    -- Taper thrust only while off-axis. A straight strike always gets full
    -- power, even on the last frame and against a very small target.
    local remaining=max(0,angle-step)
    local arc=worldSpeed*remaining/max(0.1,rate*moveDt/dt)
    local bend=clamp((remaining-0.07)/1.20,0,1)
    local close=clamp(arc/max(distance,1),0,1)*clamp(remaining/0.28,0,1)
    local demand=max(bend,close)
    drive=drive*(1-0.83*demand*demand*(3-2*demand))
    -- Aim far enough ahead that converting a CLR Vector3 to float cannot
    -- collapse a short steering command at large world coordinates.
    return add(p,mul(heading,max(512,distance))),drive,scale,intercept,t
end
return G
