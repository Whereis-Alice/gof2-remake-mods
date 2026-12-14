-- Pure collision balance. Speeds and local hull boxes are in metres / seconds
-- and metres respectively. "Mass" is a bounded gameplay weight, not tonnage.
local M = {}

local function finite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function setting(config, name, fallback, low, high)
    local value = config[name]
    if not finite(value) then return fallback end
    return clamp(value, low, high)
end

-- Return a fresh validated table; never change the caller's configuration.
-- The hard limits keep custom settings from creating unbounded ram damage.
function M.sanitizeConfig(config)
    if type(config) ~= "table" then config = {} end
    return {
        minSpeed = setting(config, "minSpeed", 10, 5, 50),
        damageDivisor = setting(config, "damageDivisor", 500, 250, 1000),
        exponent = setting(config, "exponent", 1.5, 1, 2),
        damageMultiplier = setting(config, "damageMultiplier", 10.0, 1, 20),
        -- This shared ram lethality factor applies to both ships equally.
        ramDamageMultiplier = setting(config, "ramDamageMultiplier", 2.0, 1, 4),
        maxDamageFraction = setting(config, "maxDamageFraction", 0.5, 0.01, 0.5),
        referenceSize = setting(config, "referenceSize", 20, 5, 100),
        minMass = setting(config, "minMass", 0.5, 0.5, 1),
        maxMass = setting(config, "maxMass", 4, 1, 4),
    }
end

local function weight(value, config)
    if not finite(value) or value <= 0 then value = 1 end
    return clamp(value, config.minMass, config.maxMass)
end

local function baseHull(value)
    if not finite(value) or value <= 0 then return 0 end
    return value
end

local function damage(speedLoss, effectiveHealth, config)
    if effectiveHealth == 0 or speedLoss < 5 then return 0 end
    local fraction = (speedLoss / config.damageDivisor) ^ config.exponent * config.damageMultiplier
    -- Clamp the fraction before multiplying so extreme finite speed or HP
    -- values cannot overflow into an unbounded damage request.
    fraction = math.min(config.maxDamageFraction, fraction)
    return effectiveHealth * fraction
end

-- Describe the same per-side curve used by the live collision runtime. The
-- detailed result is also sent to the optional diagnostic mod, so keep this
-- function as the single source of thresholds, losses, and damage caps.
function M.calculateDetailed(relativeNormalSpeed, massA, massB, effectiveHealthA, effectiveHealthB, config)
    config = M.sanitizeConfig(config)
    massA, massB = weight(massA, config), weight(massB, config)
    effectiveHealthA, effectiveHealthB = baseHull(effectiveHealthA), baseHull(effectiveHealthB)
    local speed = finite(relativeNormalSpeed) and math.max(0, relativeNormalSpeed) or 0
    local total = massA + massB
    -- Multiply by the ratio, rather than speed * mass / total: it also avoids
    -- overflowing on a finite speed near the floating point limit.
    local lossA = speed * (massB / total)
    local lossB = speed * (massA / total)
    local eligible = finite(relativeNormalSpeed) and relativeNormalSpeed >= config.minSpeed
        and effectiveHealthA > 0 and effectiveHealthB > 0
    local baseA = eligible and damage(lossA, effectiveHealthA, config) or 0
    local baseB = eligible and damage(lossB, effectiveHealthB, config) or 0
    local requestedA = math.min(effectiveHealthA, baseA * config.ramDamageMultiplier)
    local requestedB = math.min(effectiveHealthB, baseB * config.ramDamageMultiplier)
    return {
        speed = speed, massA = massA, massB = massB,
        effectiveHealthA = effectiveHealthA, effectiveHealthB = effectiveHealthB,
        lossA = lossA, lossB = lossB,
        baseA = baseA, baseB = baseB,
        requestedA = requestedA, requestedB = requestedB,
        minSpeed = config.minSpeed, divisor = config.damageDivisor,
        exponent = config.exponent, multiplier = config.damageMultiplier,
        baseCapFraction = config.maxDamageFraction,
        finalMultiplier = config.ramDamageMultiplier,
    }
end

-- Use the closing speed projected onto the A -> B contact normal, before
-- either ship is pushed out. No extra booster multiplier belongs here.
-- Each ship uses its own maximum hull + armor pool as its damage baseline.
-- Shields stay a separate first-absorption pool, as in the native game.
function M.calculate(relativeNormalSpeed, massA, massB, effectiveHealthA, effectiveHealthB, config)
    local detail = M.calculateDetailed(relativeNormalSpeed, massA, massB,
        effectiveHealthA, effectiveHealthB, config)
    return detail.baseA, detail.baseB
end

local function component(vector, key, index)
    local value = vector[key]
    if value == nil then value = vector[index] end
    if not finite(value) then return nil end
    return value
end

local function vector3(vector)
    if type(vector) ~= "table" then return nil end
    local x, y, z = component(vector, "x", 1), component(vector, "y", 2),
        component(vector, "z", 3)
    if x == nil or y == nil or z == nil then return nil end
    return x, y, z
end

-- Every box must already be expressed in the SAME ship-local coordinate
-- frame, with model scaling applied. Supported shapes:
--   { center = {x,y,z}, size = {x,y,z} }
--   { center/centre = {x,y,z}, half = {x,y,z} }
-- Vectors may use named fields or numeric indices. An omitted centre is zero.
-- Enclose the hull boxes once instead of summing volumes: duplicate / touching
-- / overlapping collision shapes do not multiply the ship's gameplay weight.
-- Effects and helper meshes must be excluded by the caller.
function M.massFromBoxes(localBoxes, config)
    config = M.sanitizeConfig(config)
    if type(localBoxes) ~= "table" then return 1 end
    local minX, minY, minZ, maxX, maxY, maxZ
    for index = 1, math.min(#localBoxes, 256) do
        local box = localBoxes[index]
        if type(box) == "table" then
            local center = box.center or box.centre or {0, 0, 0}
            local cx, cy, cz = vector3(center)
            local hx, hy, hz
            if box.size ~= nil then
                hx, hy, hz = vector3(box.size)
                if hx then hx, hy, hz = hx / 2, hy / 2, hz / 2 end
            else
                hx, hy, hz = vector3(box.half)
            end
            if cx and hx and hx > 0 and hy > 0 and hz > 0 then
                local x0, y0, z0, x1, y1, z1 = cx - hx, cy - hy, cz - hz,
                    cx + hx, cy + hy, cz + hz
                if finite(x0) and finite(y0) and finite(z0)
                    and finite(x1) and finite(y1) and finite(z1) then
                    if minX == nil then
                        minX, minY, minZ, maxX, maxY, maxZ = x0, y0, z0, x1, y1, z1
                    else
                        minX, minY, minZ = math.min(minX, x0), math.min(minY, y0), math.min(minZ, z0)
                        maxX, maxY, maxZ = math.max(maxX, x1), math.max(maxY, y1), math.max(maxZ, z1)
                    end
                end
            end
        end
    end
    if minX == nil then return 1 end
    local dx, dy, dz = maxX - minX, maxY - minY, maxZ - minZ
    if dx <= 0 or dy <= 0 or dz <= 0 then return 1 end
    -- Cube-root volume / reference size, evaluated in logs to avoid overflow
    -- from dx * dy * dz. The clamped result never depends on a ship's HP,
    -- shield, cargo price or current damage state.
    local logWeight = (math.log(dx) + math.log(dy) + math.log(dz)) / 3
        - math.log(config.referenceSize)
    if logWeight <= math.log(config.minMass) then return config.minMass end
    if logWeight >= math.log(config.maxMass) then return config.maxMass end
    return clamp(math.exp(logWeight), config.minMass, config.maxMass)
end

return M
