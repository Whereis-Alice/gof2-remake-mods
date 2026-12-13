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
        damageDivisor = setting(config, "damageDivisor", 250, 200, 1000),
        exponent = setting(config, "exponent", 1.0, 1, 2),
        damageMultiplier = setting(config, "damageMultiplier", 5.0, 1, 5),
        -- The enemy-facing combat pass is tuned separately so the shared
        -- player/NPC physics baseline remains inspectable and symmetric.
        enemyDamageMultiplier = setting(config, "enemyDamageMultiplier", 2.0, 1, 4),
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

local function damage(speedLoss, sharedHull, cap, config)
    if sharedHull == 0 or cap == 0 or speedLoss <= 0 then return 0 end
    local fraction = (speedLoss / config.damageDivisor) ^ config.exponent * config.damageMultiplier
    -- Clamp before multiplication: neither extreme mod HP nor a finite but
    -- enormous speed can overflow into an unbounded damage request.
    fraction = math.min(cap / sharedHull, fraction)
    return math.min(cap, sharedHull * fraction)
end

-- Use the closing speed projected onto the A -> B contact normal, before
-- either ship is pushed out. No extra booster multiplier belongs here.
-- Both structural baselines must be known; unknown weight uses 1.
function M.calculate(relativeNormalSpeed, massA, massB, baseHullA, baseHullB, config)
    config = M.sanitizeConfig(config)
    if not finite(relativeNormalSpeed) or relativeNormalSpeed < config.minSpeed then
        return 0, 0
    end
    massA, massB = weight(massA, config), weight(massB, config)
    local total = massA + massB
    -- Multiply by the ratio, rather than speed * mass / total: it also avoids
    -- overflowing on a finite speed near the floating point limit.
    local lossA = relativeNormalSpeed * (massB / total)
    local lossB = relativeNormalSpeed * (massA / total)
    baseHullA, baseHullB = baseHull(baseHullA), baseHull(baseHullB)
    if baseHullA == 0 or baseHullB == 0 then return 0, 0 end
    local small, large = math.min(baseHullA, baseHullB), math.max(baseHullA, baseHullB)
    -- Geometric mean, limited to twice the weaker hull. Compute the ratio
    -- first so two huge finite hull values never need to be multiplied.
    local sharedHull = small * math.min(2, math.sqrt(large / small))
    local cap = small * config.maxDamageFraction
    return damage(lossA, sharedHull, cap, config),
        damage(lossB, sharedHull, cap, config)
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
