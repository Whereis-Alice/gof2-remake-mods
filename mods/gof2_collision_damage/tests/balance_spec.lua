-- Run from the mod directory with Lua, or call the returned function with a
-- balance module supplied by an offline harness (Lua 5.2 / MoonSharp friendly).
local function run(balance)
    local count = 0
    local function check(condition, message)
        count = count + 1
        assert(condition, message)
    end
    local function near(actual, expected, message)
        check(math.abs(actual - expected) <= 1e-9 * math.max(1, math.abs(expected)), message)
    end
    local function zeroPair(speed, message)
        local a, b = balance.calculate(speed, 1, 1, 1000, 1000)
        near(a, 0, message .. " A")
        near(b, 0, message .. " B")
    end

    local a, b = balance.calculate(100, 1, 1, 1000, 2000)
    near(a, 1000 * (50 / 500) ^ 1.5, "equal weights split closing speed")
    near(b, a * 2, "each side uses its own structural baseline")

    a, b = balance.calculate(400, 4, 1, 4000, 1000)
    near(a, 4000 * (80 / 500) ^ 1.5, "heavy hull loses less speed")
    near(b, 500, "light hull single hit cap")
    local swappedA, swappedB = balance.calculate(400, 1, 4, 1000, 4000)
    near(swappedA, b, "swapping ships swaps damage A")
    near(swappedB, a, "swapping ships swaps damage B")

    zeroPair(-100, "separating / grazing negative normal speed")
    zeroPair(0, "stationary contact")
    zeroPair(9.999, "below default ten metre threshold")
    a, b = balance.calculate(10, 1, 1, 1000, 1000)
    near(a, 1, "threshold equality is a valid impact")
    near(b, 1, "threshold is symmetric")

    a, b = balance.calculate(100, nil, "unknown", 1000, 1000)
    near(a, 1000 * (50 / 500) ^ 1.5, "unknown masses use equal baseline")
    near(b, a, "unknown masses remain symmetric")
    a, b = balance.calculate(100, 1, 1, nil, 1000)
    near(a, 0, "unknown hull does not invent hitpoints")
    check(b > 0, "unknown A hull does not suppress known B damage")
    a, b = balance.calculate(100, 1, 1, -100, "bad")
    near(a, 0, "negative structural baseline")
    near(b, 0, "nonnumeric structural baseline")

    local nan = 0 / 0
    zeroPair(nan, "NaN speed")
    zeroPair(math.huge, "positive infinite speed")
    zeroPair(-math.huge, "negative infinite speed")
    zeroPair(nil, "missing speed")
    zeroPair("100", "nonnumeric speed")
    a, b = balance.calculate(100, math.huge, nan, math.huge, 1000)
    near(a, 0, "infinite hull is invalid")
    near(b, 1000 * (50 / 500) ^ 1.5, "nonfinite masses safely default to one")
    a, b = balance.calculate(1e308, 4, 4, 1e308, 1000)
    near(a, 5e307, "finite extreme speed and HP cap before multiplication")
    near(b, 500, "finite extreme speed cap B")

    a, b = balance.calculate(2000, 1, 1, 1000, 1000, {maxDamageFraction = 99})
    near(a, 500, "custom cap cannot exceed fifty percent")
    near(b, 500, "custom cap applies to both ships")
    local config = balance.sanitizeConfig({minSpeed = -1, damageDivisor = 0, exponent = nan,
        maxDamageFraction = math.huge, referenceSize = -20, minMass = -2, maxMass = 200})
    near(config.minSpeed, 5, "minimum impact speed bounded")
    near(config.damageDivisor, 200, "divisor remains positive")
    near(config.exponent, 1.5, "NaN setting falls back")
    near(config.maxDamageFraction, 0.5, "infinite setting falls back")
    near(config.referenceSize, 5, "reference size remains positive")
    near(config.minMass, 0.5, "minimum weight bounded")
    near(config.maxMass, 4, "maximum weight bounded")
    local original = {minSpeed = 20}
    config = balance.sanitizeConfig(original)
    config.minSpeed = 30
    near(original.minSpeed, 20, "sanitization never mutates caller configuration")
    a, b = balance.calculate(19, 1, 1, 1000, 1000, original)
    near(a, 0, "custom threshold A")
    near(b, 0, "custom threshold B")

    local cube = {center = {0, 0, 0}, size = {20, 20, 20}}
    near(balance.massFromBoxes({cube}), 1, "twenty metre reference cube")
    near(balance.massFromBoxes({cube, cube, cube}), 1, "overlapping duplicate boxes do not increase weight")
    near(balance.massFromBoxes({{centre = {x = 0, y = 0, z = 0}, half = {x = 10, y = 10, z = 10}}}),
        1, "named centre and half vectors")
    local left = {center = {-5, 0, 0}, size = {10, 20, 20}}
    local right = {center = {5, 0, 0}, size = {10, 20, 20}}
    near(balance.massFromBoxes({left, right}), 1, "adjacent slices enclose one hull")
    near(balance.massFromBoxes({{size = {40, 40, 40}}}), 2, "uniform double size doubles weight")
    near(balance.massFromBoxes({{size = {1000, 1000, 1000}}}), 4, "giant hull weight cap")
    near(balance.massFromBoxes({{size = {1, 1, 1}}}), 0.5, "tiny hull minimum weight")
    near(balance.massFromBoxes({{size = {10, 20, 40}}}), 1, "weight uses volume rather than largest axis")
    near(balance.massFromBoxes(nil), 1, "missing hull geometry fallback")
    near(balance.massFromBoxes({}), 1, "empty hull geometry fallback")
    near(balance.massFromBoxes({{size = {0, 20, 20}}, {size = {-20, 20, 20}},
        {size = {math.huge, 20, 20}}, {center = {nan, 0, 0}, size = {20, 20, 20}}}),
        1, "invalid geometry does not fabricate huge weight")
    near(balance.massFromBoxes({{size = {1e200, 1e200, 1e200}}}), 4,
        "huge finite dimensions avoid overflowing volume")
    near(balance.massFromBoxes({{size = {1e-200, 1e-200, 1e-200}}}), 0.5,
        "tiny finite dimensions avoid underflowing volume")
    near(balance.massFromBoxes({cube}, {referenceSize = 10}), 2, "configurable reference size")

    return count
end

return run
