-- Pure Lua 5.2 camera-distance math. Positive wheel steps move the camera in.
-- The caller retains the ship's own look point and applies the returned offset.
local M = {}

local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<math.huge
end
local function clamp(n,low,high)
    return math.max(low,math.min(high,n))
end
local function number(config,key,fallback,low,high)
    local n=config[key]
    return finite(n) and clamp(n,low,high) or fallback
end
function M.sanitize(config)
    if type(config)~="table" then config={} end
    return {
        scrollSensitivity=number(config,"scrollSensitivity",0.12,0.005,1),
        minScale=number(config,"minScale",0.35,0.05,1),
        maxScale=number(config,"maxScale",12,1,100),
        smoothRate=number(config,"smoothRate",10,0.5,50),
    }
end
local function scale(n,config,fallback)
    if not finite(n) or n<=0 then n=fallback or 1 end
    return clamp(n,config.minScale,config.maxScale)
end

function M.step(targetScale,wheelSteps,config)
    config=M.sanitize(config)
    local current=scale(targetScale,config)
    if not finite(wheelSteps) or wheelSteps==0 then return current end
    -- Saturate before multiplication/exponentiation, even for an extreme but
    -- finite device delta. Fractional high-resolution wheel steps are retained.
    if wheelSteps>0 then
        local toLimit=(math.log(current)-math.log(config.minScale))/config.scrollSensitivity
        if wheelSteps>=toLimit then return config.minScale end
    else
        local toLimit=(math.log(config.maxScale)-math.log(current))/config.scrollSensitivity
        if -wheelSteps>=toLimit then return config.maxScale end
    end
    return clamp(current*math.exp(-wheelSteps*config.scrollSensitivity),
        config.minScale,config.maxScale)
end

function M.smooth(currentScale,targetScale,dt,config)
    config=M.sanitize(config)
    local current=scale(currentScale,config)
    local target=scale(targetScale,config,current)
    if not finite(dt) or dt<=0 or current==target then return current end
    -- Resuming from a long stall should not jump immediately to a different
    -- camera distance. Ordinary frame rates use the same exponential solution.
    dt=math.min(dt,0.25)
    local alpha=1-math.exp(-config.smoothRate*dt)
    return clamp(current+(target-current)*alpha,config.minScale,config.maxScale)
end

local function vector(v)
    if type(v)~="table" or not finite(v.x) or not finite(v.y) or not finite(v.z) then return nil end
    return {x=v.x,y=v.y,z=v.z}
end

-- Conservative hull clearance, in the same ship-local metre frame as the
-- camera offsets. It does not replace the native environment collision test.
function M.minimumScale(baseOffset,lookOffset,hullBounds,config)
    config=M.sanitize(config)
    local base,look=vector(baseOffset),vector(lookOffset)
    if not base or not look or type(hullBounds)~="table" then return config.minScale end
    local center,half=vector(hullBounds.center),vector(hullBounds.half)
    if not center or not half or half.x<0 or half.y<0 or half.z<0 then return config.minScale end
    local direction={x=base.x-look.x,y=base.y-look.y,z=base.z-look.z}
    if not finite(direction.x) or not finite(direction.y) or not finite(direction.z)
        or (direction.x==0 and direction.y==0 and direction.z==0) then return config.minScale end
    local margin=math.min(100,math.max(0.5,math.max(half.x,half.y,half.z)*0.02))
    local enter,exit=-math.huge,math.huge
    for _,axis in ipairs({"x","y","z"}) do
        local low=center[axis]-half[axis]-margin
        local high=center[axis]+half[axis]+margin
        if not finite(low) or not finite(high) then return config.minScale end
        local d,origin=direction[axis],look[axis]
        if d==0 then
            if origin<low or origin>high then return config.minScale end
        else
            local first,last=(low-origin)/d,(high-origin)/d
            if first>last then first,last=last,first end
            enter=math.max(enter,first); exit=math.min(exit,last)
            if enter>exit then return config.minScale end
        end
    end
    if exit<0 then return config.minScale end
    return clamp(exit+0.001,config.minScale,config.maxScale)
end

function M.offset(baseOffset,lookOffset,ratio)
    local base,look=vector(baseOffset),vector(lookOffset)
    if not base or not look then return nil,"invalid_vector" end
    if not finite(ratio) or ratio<=0 then ratio=1 end
    if ratio==1 then return base end
    local out={x=look.x+(base.x-look.x)*ratio,
        y=look.y+(base.y-look.y)*ratio,z=look.z+(base.z-look.z)*ratio}
    if not finite(out.x) or not finite(out.y) or not finite(out.z) then
        -- Never hand the Unity bridge an infinite vector. Retain the ship's
        -- original camera offset if the input is numerically unrepresentable.
        return base,"overflow"
    end
    return out
end
return M
