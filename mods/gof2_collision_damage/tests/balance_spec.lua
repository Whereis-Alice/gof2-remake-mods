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

    local a, b = balance.calculate(30, 1, 1, 1000, 2000)
    near(a, math.sqrt(1000 * 2000) * (15 / 250) * 5, "equal weights use the shared hull baseline and fivefold multiplier")
    near(b, a, "equal weights share the same absolute impact baseline")

    a, b = balance.calculate(400, 4, 1, 4000, 1000)
    near(a, 500, "heavy hull impact respects the shared weak-hull cap")
    near(b, 500, "light hull single hit cap")
    local swappedA, swappedB = balance.calculate(400, 1, 4, 1000, 4000)
    near(swappedA, b, "swapping ships swaps damage A")
    near(swappedB, a, "swapping ships swaps damage B")

    zeroPair(-100, "separating / grazing negative normal speed")
    zeroPair(0, "stationary contact")
    zeroPair(9.999, "below default ten metre threshold")
    a, b = balance.calculate(10, 1, 1, 1000, 1000)
    near(a, 100, "threshold equality uses the fivefold default multiplier")
    near(b, a, "threshold is symmetric")

    a, b = balance.calculate(100, nil, "unknown", 1000, 1000)
    near(a, 500, "unknown masses use equal baseline and the weaker-hull cap")
    near(b, a, "unknown masses remain symmetric")
    a, b = balance.calculate(100, 1, 1, nil, 1000)
    near(a, 0, "unknown hull does not invent hitpoints")
    near(b, 0, "shared impact requires two valid hull baselines")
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
    near(b, 0, "invalid hull blocks shared baseline even when masses default safely")
    a, b = balance.calculate(1e308, 4, 4, 1e308, 1000)
    near(a, 500, "giant mod hull cannot lose more raw damage than the weaker-hull cap")
    near(b, 500, "finite extreme speed cap B")

    for _,row in ipairs({{38,380},{57,500},{100,500},{200,500},{400,500}}) do
        a,b=balance.calculate(row[1],1,1,1000,1000)
        near(a,row[2],"medium-speed damage curve A "..row[1])
        near(b,row[2],"medium-speed damage curve B "..row[1])
    end
    for _,speed in ipairs({100,200,400,1000,2500}) do
        a,b=balance.calculate(speed,4,1,4000,1000)
        check(a<=b,"heavy rammer never loses more absolute raw health than lighter target")
        check(a<=500 and b<=500,"both sides share weaker-hull impact cap")
        local x,y=balance.calculate(speed,1,4,1000,4000)
        near(x,b,"swapping asymmetric structures and weights swaps light side")
        near(y,a,"swapping asymmetric structures and weights swaps heavy side")
    end
    a,b=balance.calculate(38,4,1,4000,1000)
    near(a,304,"heavy v38 side receives the velocity-change share")
    near(b,500,"lighter v38 side reaches the shared weak-hull cap")
    a,b=balance.calculate(100,4,1,4000,1000)
    near(a,500,"heavy v100 side respects the shared weak-hull cap")
    near(b,500,"lighter v100 side respects the shared weak-hull cap")
    a,b=balance.calculate(200,4,1,4000,1000)
    near(a,500,"heavy v200 self damage reaches the shared cap")
    near(b,500,"heavy v200 target reaches cap")
    a,b=balance.calculate(100,4,1,1e9,1000)
    near(a,500,"unbounded mod HP cannot raise damage past twice weaker hull and the cap")
    near(b,500,"giant mod attacker does not grant limitless target damage")
    a,b=balance.calculate(1e308,1,1,1e308,1e308)
    near(a,5e307,"equal extreme finite hulls avoid geometric-mean overflow")
    near(b,5e307,"equal extreme finite hulls remain symmetric")
    a,b=balance.calculate(2000,4,1,4000,1000,{maxDamageFraction=0.25})
    near(a,250,"custom cap uses weaker hull A")
    near(b,250,"custom cap uses weaker hull B")

    a, b = balance.calculate(2000, 1, 1, 1000, 1000, {maxDamageFraction = 99})
    near(a, 500, "custom cap cannot exceed fifty percent")
    near(b, 500, "custom cap applies to both ships")
    local config = balance.sanitizeConfig({minSpeed = -1, damageDivisor = 0, exponent = nan,
        maxDamageFraction = math.huge, referenceSize = -20, minMass = -2, maxMass = 200})
    near(config.minSpeed, 5, "minimum impact speed bounded")
    near(config.damageDivisor, 200, "divisor remains positive")
    near(config.exponent, 1.0, "NaN setting falls back")
    near(config.damageMultiplier, 5.0, "fivefold multiplier stays within its configured maximum")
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
