-- Pure Lua OBB contact detection. World distances use the caller's units.
-- normal always points from A toward B. Touching counts as contact.
local M = {}
local EPS = 1e-7
local AXIS_EPS = 1e-12
local ROTATION_STEPS = 192

local function finite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end
local function vec(v)
    if type(v) ~= "table" or not finite(v.x) or not finite(v.y) or not finite(v.z) then return nil end
    return {x = v.x, y = v.y, z = v.z}
end
local function add(a, b) return {x=a.x+b.x, y=a.y+b.y, z=a.z+b.z} end
local function sub(a, b) return {x=a.x-b.x, y=a.y-b.y, z=a.z-b.z} end
local function mul(a, s) return {x=a.x*s, y=a.y*s, z=a.z*s} end
local function dot(a, b) return a.x*b.x+a.y*b.y+a.z*b.z end
local function cross(a, b)
    return {x=a.y*b.z-a.z*b.y, y=a.z*b.x-a.x*b.z, z=a.x*b.y-a.y*b.x}
end
local function length(a) return math.sqrt(dot(a, a)) end
local function unit(a)
    local n = length(a)
    if n <= AXIS_EPS then return nil end
    return mul(a, 1/n)
end
local function lerp(a, b, t) return add(a, mul(sub(b, a), t)) end
local function clamp(n, lo, hi) return math.max(lo, math.min(hi, n)) end

local function box(value)
    if type(value) ~= "table" then return nil end
    local center, half = vec(value.center), vec(value.half)
    local axes = value.axes
    if not center or not half or half.x < 0 or half.y < 0 or half.z < 0 or type(axes) ~= "table" then return nil end
    local x, y, z = vec(axes[1]), vec(axes[2]), vec(axes[3])
    if not x or not y or not z then return nil end
    x, y, z = unit(x), unit(y), unit(z)
    if not x or not y or not z or math.abs(dot(x,y)) > 1e-5
        or math.abs(dot(x,z)) > 1e-5 or math.abs(dot(y,z)) > 1e-5 then return nil end
    -- Axis signs do not change an OBB. Canonicalize a left-handed basis for slerp.
    z = unit(cross(x,y))
    y = unit(cross(z,x))
    return {center=center, axes={x,y,z}, half=half}
end

local function projection(b, axis)
    return math.abs(dot(b.axes[1],axis))*b.half.x
        + math.abs(dot(b.axes[2],axis))*b.half.y
        + math.abs(dot(b.axes[3],axis))*b.half.z
end
local function satAxes(a, b)
    local axes = {a.axes[1],a.axes[2],a.axes[3],b.axes[1],b.axes[2],b.axes[3]}
    for i=1,3 do
        for j=1,3 do
            local c = cross(a.axes[i], b.axes[j])
            -- Parallel axes provide no extra separating direction.
            if dot(c,c) > AXIS_EPS*AXIS_EPS then axes[#axes+1] = unit(c) end
        end
    end
    return axes
end
local function sat(a, b)
    local delta = sub(b.center,a.center)
    local depth, normal, greatestGap = math.huge, nil, 0
    for _, axis in ipairs(satAxes(a,b)) do
        local s = dot(delta,axis)
        local overlap = projection(a,axis)+projection(b,axis)-math.abs(s)
        if overlap < 0 then greatestGap = math.max(greatestGap,-overlap) end
        if overlap < depth then
            depth = overlap
            normal = s < 0 and mul(axis,-1) or axis
        end
    end
    if greatestGap > EPS then return nil, greatestGap end
    return {normal=normal, depth=math.max(0,depth), t=1}, 0
end

function M.overlap(a, b)
    a, b = box(a), box(b)
    if not a or not b then return nil, "invalid_box" end
    local hit = sat(a,b)
    return hit
end

local function quaternion(b)
    local x,y,z = b.axes[1],b.axes[2],b.axes[3]
    local trace = x.x+y.y+z.z
    local q
    if trace > 0 then
        local s = math.sqrt(trace+1)*2
        q = {w=s/4,x=(y.z-z.y)/s,y=(z.x-x.z)/s,z=(x.y-y.x)/s}
    elseif x.x > y.y and x.x > z.z then
        local s = math.sqrt(1+x.x-y.y-z.z)*2
        q = {w=(y.z-z.y)/s,x=s/4,y=(y.x+x.y)/s,z=(z.x+x.z)/s}
    elseif y.y > z.z then
        local s = math.sqrt(1+y.y-x.x-z.z)*2
        q = {w=(z.x-x.z)/s,x=(y.x+x.y)/s,y=s/4,z=(z.y+y.z)/s}
    else
        local s = math.sqrt(1+z.z-x.x-y.y)*2
        q = {w=(x.y-y.x)/s,x=(z.x+x.z)/s,y=(z.y+y.z)/s,z=s/4}
    end
    local n = math.sqrt(q.w*q.w+q.x*q.x+q.y*q.y+q.z*q.z)
    return {w=q.w/n,x=q.x/n,y=q.y/n,z=q.z/n}
end
local function qdot(a,b) return a.w*b.w+a.x*b.x+a.y*b.y+a.z*b.z end
local function slerp(a,b,t)
    local d = qdot(a,b)
    if d < 0 then b={w=-b.w,x=-b.x,y=-b.y,z=-b.z}; d=-d end
    d = clamp(d,-1,1)
    local l,r
    if d > 0.9995 then l,r=1-t,t
    else
        local angle=math.acos(d)
        local divisor=math.sin(angle)
        l,r=math.sin((1-t)*angle)/divisor,math.sin(t*angle)/divisor
    end
    local q={w=a.w*l+b.w*r,x=a.x*l+b.x*r,y=a.y*l+b.y*r,z=a.z*l+b.z*r}
    local n=math.sqrt(qdot(q,q))
    return {w=q.w/n,x=q.x/n,y=q.y/n,z=q.z/n}
end
local function qaxes(q)
    local x,y,z,w=q.x,q.y,q.z,q.w
    return {
        {x=1-2*(y*y+z*z),y=2*(x*y+z*w),z=2*(x*z-y*w)},
        {x=2*(x*y-z*w),y=1-2*(x*x+z*z),z=2*(y*z+x*w)},
        {x=2*(x*z+y*w),y=2*(y*z-x*w),z=1-2*(x*x+y*y)}
    }
end
local function pose(a,b,t,qa,qb)
    return {center=lerp(a.center,b.center,t),half=lerp(a.half,b.half,t),
        axes=qa and qaxes(slerp(qa,qb,t)) or a.axes}
end
function M.interpolate(a,b,t)
    a,b=box(a),box(b)
    if not a or not b or not finite(t) then return nil,"invalid_box" end
    return pose(a,b,clamp(t,0,1),quaternion(a),quaternion(b))
end

local function fixedAxes(a,b)
    for i=1,3 do
        local d=sub(a.axes[i],b.axes[i])
        if dot(d,d) > 1e-18 then return false end
    end
    return true
end
local function broad(a0,a1,b0,b1)
    -- Sphere envelopes contain every rotation and every linearly changing half-size.
    local ra=math.max(length(a0.half),length(a1.half))
    local rb=math.max(length(b0.half),length(b1.half))
    for _,k in ipairs({"x","y","z"}) do
        local amin=math.min(a0.center[k],a1.center[k])-ra
        local amax=math.max(a0.center[k],a1.center[k])+ra
        local bmin=math.min(b0.center[k],b1.center[k])-rb
        local bmax=math.max(b0.center[k],b1.center[k])+rb
        if amax < bmin-EPS or bmax < amin-EPS then return false end
    end
    return true
end

local function linearSweep(a0,a1,b0,b1)
    local initial=sat(a0,b0)
    if initial then initial.t=0; return initial end
    local delta0=sub(b0.center,a0.center)
    local deltaRate=sub(sub(b1.center,b0.center),sub(a1.center,a0.center))
    local enter,leave=0,1
    local function inequality(value,rate)
        -- value + rate*t <= 0, over the frame's normalized interval.
        if math.abs(rate) < 1e-14 then return value <= 0 end
        local boundary=-value/rate
        if rate > 0 then leave=math.min(leave,boundary)
        else enter=math.max(enter,boundary) end
        return enter <= leave and leave >= 0 and enter <= 1
    end
    for _,axis in ipairs(satAxes(a0,b0)) do
        local s0,sRate=dot(delta0,axis),dot(deltaRate,axis)
        local r0=projection(a0,axis)+projection(b0,axis)
        local r1=projection(a1,axis)+projection(b1,axis)
        local rRate=r1-r0
        if not inequality(s0-r0-EPS,sRate-rRate)
            or not inequality(-s0-r0-EPS,-sRate-rRate) then return nil end
    end
    local t=clamp(enter,0,1)
    local hit=sat(pose(a0,a1,t),pose(b0,b1,t))
    -- The interval is analytic; the tiny inward step only absorbs floating rounding.
    if not hit and t < leave then
        t=math.min(leave,t+1e-10)
        hit=sat(pose(a0,a1,t),pose(b0,b1,t))
    end
    if hit then hit.t=t end
    return hit
end

local function angularSpeedBound(a,b)
    local d=clamp(math.abs(qdot(a,b)),0,1)
    local angle=2*math.acos(d)
    -- Near identity slerp uses normalized linear interpolation. Its greatest
    -- angular speed is 4*tan(angle/4), slightly above the average angle.
    return d > 0.9995 and 4*math.tan(angle/4) or angle
end
local function rotatingSweep(a0,a1,b0,b1)
    local qa0,qa1,qb0,qb1=quaternion(a0),quaternion(a1),quaternion(b0),quaternion(b1)
    local ra=math.max(length(a0.half),length(a1.half))
    local rb=math.max(length(b0.half),length(b1.half))
    -- Bound the speed of every relative point, including rotation and resizing.
    -- A SAT separating gap is a lower bound on actual separation. Advancing by
    -- less than gap/speedBound cannot step over any physical contact.
    local speedBound=length(sub(sub(b1.center,b0.center),sub(a1.center,a0.center)))
        +angularSpeedBound(qa0,qa1)*ra+angularSpeedBound(qb0,qb1)*rb
        +length(sub(a1.half,a0.half))+length(sub(b1.half,b0.half))
    local t=0
    for _=1,ROTATION_STEPS do
        local hit,gap=sat(pose(a0,a1,t,qa0,qa1),pose(b0,b1,t,qb0,qb1))
        if hit then hit.t=t; return hit end
        if speedBound <= AXIS_EPS or gap > speedBound*(1-t)+EPS then return nil end
        local nextT=math.min(1,t+0.9*gap/speedBound)
        if nextT <= t then return nil,"rotation_limit" end
        if nextT == 1 then
            local last=sat(a1,b1)
            if last then last.t=1 end
            return last
        end
        t=nextT
    end
    -- Explicitly report an unresolved rotating trajectory; a broadphase overlap
    -- alone is never returned as a contact and expensive loops never freeze play.
    return nil,"rotation_limit"
end

function M.sweep(a0,a1,b0,b1)
    a0,a1,b0,b1=box(a0),box(a1),box(b0),box(b1)
    if not a0 or not a1 or not b0 or not b1 then return nil,"invalid_box" end
    if not broad(a0,a1,b0,b1) then return nil end
    if fixedAxes(a0,a1) and fixedAxes(b0,b1) then return linearSweep(a0,a1,b0,b1) end
    return rotatingSweep(a0,a1,b0,b1)
end

function M.contact(shapesA0,shapesA1,shapesB0,shapesB1,allowSweep)
    if type(shapesA1) ~= "table" or type(shapesB1) ~= "table" then return nil,"invalid_shapes" end
    local first,status
    for i,a1 in ipairs(shapesA1) do
        for j,b1 in ipairs(shapesB1) do
            local hit,why
            if allowSweep then
                hit,why=M.sweep(shapesA0 and shapesA0[i] or a1,a1,shapesB0 and shapesB0[j] or b1,b1)
            else hit,why=M.overlap(a1,b1) end
            if why and why ~= 0 then status=why end
            if hit and (not first or hit.t < first.t or (hit.t == first.t and hit.depth > first.depth)) then
                hit.indexA,hit.indexB=i,j
                first=hit
            end
        end
    end
    return first,status
end

return M
