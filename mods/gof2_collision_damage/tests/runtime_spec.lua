-- Offline Lua 5.2 tests. Pass the real runtime, geometry and balance modules.
-- A fourth argument containing scripts/main.lua also checks its installed hooks.
local function run(Runtime, geometry, balance, mainSource)
    local count = 0
    local function check(ok, message)
        count = count + 1
        assert(ok, message)
    end
    local function near(actual, expected, message)
        check(math.abs(actual - expected) <= 1e-8 * math.max(1, math.abs(expected)), message)
    end
    local function finite(n)
        return type(n) == "number" and n == n and math.abs(n) < math.huge
    end
    local function vector(x, y, z) return {x = x or 0, y = y or 0, z = z or 0} end
    local function fixture(changes)
        local config = {
            enabled = true, minSpeed = 10, damageDivisor = 500, exponent = 1.5,
            maxDamageFraction = 0.5, referenceSize = 20, minMass = 0.5, maxMass = 4,
            graceSeconds = 0.5, releaseSeconds = 0.12, activeRangeMeters = 2500,
            maxSweepMeters = 300, teleportSpeedMps = 3000, separationSkinMeters = 0.02,
            maxCorrectionMeters = 100, massOverrides = {}, debug = false
        }
        for k, v in pairs(changes or {}) do config[k] = v end
        local f = {frame = 0, mode = "none", scene = "Space", damage = {}, places = {},
            kills = {}, logs = {}, syncs = 0, feedback = 0, resets = 0}
        f.player = {id = 1, object = {}, collision = {}, target = {}, kind = "player", position = vector(-100),
            allowed = true, alive = true, baseHull = 1000, slices = 1}
        f.enemy = {id = 2, object = {}, target = {}, kind = "npc", spec = {ship = 42},
            position = vector(100), hostile = true, alive = true, baseHull = 1000, slices = 1}
        local A = {}
        f.adapter = A
        function A.active(c) return c.enabled ~= false and f.mode == "none" and f.scene == "Space" end
        function A.player() return f.player end
        function A.npc(object) return object == f.enemy.object and f.enemy or nil end
        function A.playerAllowed(a) return a and a.allowed and a.alive end
        function A.npcAllowed(a) return a and a.hostile and not a.wingman and a.alive end
        function A.near() return true end
        function A.frame() return f.frame end
        function A.field(object, name) return object and object[name] end
        function A.pose(a)
            if a.noGeometry then return nil end
            local boxes, shapes = {}, {}
            for i = 1, a.slices do
                boxes[i] = {center = vector(), half = vector(10, 10, 10)}
                shapes[i] = {center = vector(a.position.x, a.position.y, a.position.z),
                    half = vector(10, 10, 10), axes = {vector(1), vector(0, 1), vector(0, 0, 1)}}
            end
            return {position = vector(a.position.x, a.position.y, a.position.z),
                shapes = shapes, localBoxes = boxes, baseHull = a.baseHull}
        end
        function A.place(a, position)
            f.places[#f.places + 1] = {actor = a, position = position}
            a.position = vector(position.x, position.y, position.z)
        end
        function A.sync() f.syncs = f.syncs + 1 end
        function A.damage(a, amount, byNpc, normal)
            f.damage[#f.damage + 1] = {actor = a, amount = amount, byNpc = byNpc, normal = normal}
            if a.remaining then
                a.remaining = a.remaining - amount
                if a.remaining <= 0 then
                    a.alive = false
                    f.kills[#f.kills + 1] = {actor = a, byPlayer = not byNpc}
                end
            end
            return true
        end
        function A.pushFeedback() f.feedback = f.feedback + 1 end
        function A.reset() f.resets = f.resets + 1 end
        function A.log(text) f.logs[#f.logs + 1] = text end
        function A.warn(_, text) A.log(text) end
        function A.notice(text) A.log(text) end
        function A.obstacleTarget(object) return object.target end
        local r = Runtime.new(A, config, geometry, balance)
        r.ready = true
        f.runtime, f.config = r, config
        function f.capture(number, p0, p1, n0, n1)
            f.frame = number
            f.player.position, f.enemy.position = vector(p0), vector(n0)
            r.captureBegin("player", f.player.object)
            f.player.position = vector(p1)
            r.captureEnd("player", f.player.object)
            r.captureBegin("npc", f.enemy.object)
            f.enemy.position = vector(n1)
            r.captureEnd("npc", f.enemy.object)
        end
        function f.step(number, p0, p1, n0, n1, dt)
            f.capture(number, p0, p1, n0, n1)
            r.tick(dt or 0.1)
        end
        function f.warm() f.step(1, -100, -100, 100, 100) end
        return f
    end

    local f = fixture()
    f.warm()
    f.step(2, 0, 10, 21, 21)
    local expectedPlayer, expectedEnemy = balance.calculate(100, 1, 1, 1000, 1000, f.config)
    check(#f.damage == 2, "one player ram applies one hit to each ship")
    near(f.damage[1].amount, expectedEnemy, "enemy receives the real balance result")
    near(f.damage[2].amount, expectedPlayer, "player receives the real balance result")
    check(f.damage[1].actor == f.enemy and not f.damage[1].byNpc, "player ram keeps player attribution")
    check(f.damage[2].actor == f.player and f.damage[2].byNpc, "player damage is an NPC hit")
    check(f.runtime.statistics.hits == 1 and f.feedback == 1, "pair settlement gives one feedback event")
    check(f.player.position.x < 10 and f.enemy.position.x > 21, "both hulls are separated")
    f.runtime.tick(0.1)
    check(#f.damage == 2, "repeated lateUpdate in the same frame cannot double damage")
    f.step(3, 0, 10, 21, 21)
    check(#f.damage == 2, "continued contact stays latched")
    for frame = 4, 9 do f.step(frame, -100, -100, 100, 100) end
    f.step(10, 0, 10, 21, 21)
    check(#f.damage == 4 and f.runtime.statistics.hits == 2,
        "separation and elapsed grace allow a later collision")

    f = fixture()
    f.warm()
    f.enemy.remaining = 10
    f.step(2, 0, 0, 31, 11)
    check(#f.damage == 2 and f.damage[1].byNpc, "NPC moving into a still player hurts itself as an NPC")
    check(#f.kills == 1 and not f.kills[1].byPlayer, "NPC suicide collision does not grant a player kill")
    check(f.damage[2].byNpc, "NPC ram still hurts the player through NPC damage")

    f = fixture()
    f.player.slices, f.enemy.slices = 3, 4
    f.warm()
    f.step(2, 0, 10, 21, 21)
    check(#f.damage == 2 and f.runtime.statistics.hits == 1,
        "overlapping hull slices do not multiply pair damage")

    f = fixture()
    f.step(1, 0, 10, 21, 21)
    check(#f.damage == 0, "initial spawn overlap is a warm-up contact")
    f.step(2, 0, 10, 21, 21)
    check(#f.damage == 0, "warm-up overlap cannot become a free next-frame hit")

    f = fixture()
    f.warm()
    f.capture(2, 0, 10, 21, 21)
    f.runtime.tick(0)
    check(#f.damage == 0 and next(f.runtime.states) == nil, "pause clears motion samples without damage")
    f.step(3, 0, 10, 21, 21)
    check(#f.damage == 0, "first frame after pause re-establishes motion samples")
    f.runtime.reset(true)
    check(f.resets == 1 and next(f.runtime.pairs) == nil, "scene reset clears adapter caches and contact pairs")
    f.step(4, 0, 10, 21, 21)
    check(#f.damage == 0, "first frame after a scene reset is also warm-up")

    f = fixture()
    f.warm()
    f.capture(2, 0, 10, 21, 21)
    f.frame = 3
    f.runtime.tick(0.1)
    check(#f.damage == 0, "a stale frame cannot settle a collision")
    f.capture(4, 0, 10, 21, 21)
    f.runtime.tick(0.5)
    check(#f.damage == 0 and next(f.runtime.states) == nil, "long frame gaps reset the samples")

    f = fixture()
    f.warm()
    f.step(2, 0, 400, 411, 411)
    check(#f.damage == 0 and f.runtime.statistics.teleports == 1,
        "long teleport travel never becomes collision damage")
    check(#f.places > 0, "teleport landing overlap is separated without damaging either ship")
    f = fixture()
    f.warm()
    f.step(2, 0, 100, 111, 111, 0.01)
    check(#f.damage == 0 and f.runtime.statistics.teleports == 1,
        "extreme speed is filtered even below the sweep-distance limit")

    for _, flag in ipairs({"hostile", "wingman", "noGeometry"}) do
        f = fixture()
        f.warm()
        if flag == "hostile" then f.enemy.hostile = false
        elseif flag == "wingman" then f.enemy.wingman = true
        else f.enemy.noGeometry = true end
        f.step(2, 0, 10, 21, 21)
        check(#f.damage == 0, "enemy filtering preserves " .. flag .. " fallback")
        check(not f.runtime.handlesNative(f.enemy.target), "unhandled enemy keeps its native collision")
    end
    for _, flag in ipairs({"multiplayer", "scene", "player", "disabled", "not_ready"}) do
        f = fixture()
        f.warm()
        if flag == "multiplayer" then f.mode = "host"
        elseif flag == "scene" then f.scene = "Station"
        elseif flag == "player" then f.player.allowed = false
        elseif flag == "disabled" then f.config.enabled = false
        else f.runtime.ready = false end
        f.step(2, 0, 10, 21, 21)
        check(#f.damage == 0, "inactive runtime does not damage: " .. flag)
        check(not f.runtime.handlesNative(f.enemy.target), "inactive runtime keeps native handling: " .. flag)
    end

    f = fixture({massOverrides = {["42"] = -1}})
    f.warm()
    f.step(2, 0, 10, 21, 21)
    check(#f.places > 0, "invalid mass overrides still permit a bounded separation")
    for _, actor in ipairs({f.player, f.enemy}) do
        local position = f.runtime.states[actor.id].after.position
        check(finite(position.x) and finite(position.y) and finite(position.z),
            "invalid mass overrides cannot poison a runtime pose")
    end
    for _, placed in ipairs(f.places) do
        check(finite(placed.position.x) and finite(placed.position.y) and finite(placed.position.z),
            "invalid mass overrides cannot produce nonfinite correction positions")
    end

    f = fixture()
    local originalCalls = 0
    f.runtime.nativeUpdate(function(self)
        originalCalls = originalCalls + 1
        check(f.runtime.nativeContext == self, "native collision context is visible only inside its original")
    end, f.player.object)
    check(originalCalls == 1 and f.runtime.nativeContext == nil, "native Update runs once and restores context")
    local ok = pcall(f.runtime.nativeUpdate, function()
        originalCalls = originalCalls + 1
        error("deliberate native failure")
    end, f.player.object)
    check(not ok and originalCalls == 2 and f.runtime.nativeContext == nil,
        "a failed original is not retried and cannot leave suppression context behind")

    f = fixture()
    f.warm()
    f.capture(2, 0, 10, 21, 21)
    f.runtime.nativeUpdate(function() f.player.position = vector(-100) end, f.player.collision)
    near(f.runtime.states[f.player.id].after.position.x, -100,
        "native station push-out refreshes the real player pose")
    near(f.runtime.states[f.player.id].motionAfter.position.x, 10,
        "native station push-out retains the raw movement sample")
    f.runtime.tick(0.1)
    check(#f.damage == 0 and #f.places == 0 and f.feedback == 0,
        "a station-separated player is not hit or placed using its obsolete enemy contact")
    near(f.player.position.x, -100, "enemy settlement cannot undo the native station push-out")

    f = fixture()
    f.warm()
    f.capture(2, 0, 10, 21, 21)
    f.runtime.nativeUpdate(function() f.player.position = vector(8) end, f.player.collision)
    f.runtime.tick(0.1)
    check(#f.damage == 2, "an enemy still touching the corrected pose settles normally")
    near(f.damage[1].amount, expectedEnemy,
        "enemy damage uses raw flight speed rather than station correction displacement")
    near(f.damage[2].amount, expectedPlayer,
        "player damage uses raw flight speed after native correction")
    near(f.player.position.x, 8 - (7 + f.config.separationSkinMeters) / 2,
        "enemy push-out begins at the native corrected player position")

    f = fixture()
    f.warm()
    local secondEnemy = {id = 3, object = {}, target = {}, kind = "npc", spec = {ship = 43},
        position = vector(100), hostile = true, alive = true, baseHull = 1000, slices = 1}
    local previousNpc = f.adapter.npc
    f.adapter.npc = function(object)
        return object == secondEnemy.object and secondEnemy or previousNpc(object)
    end
    f.runtime.captureBegin("npc", secondEnemy.object)
    f.runtime.captureEnd("npc", secondEnemy.object)
    f.capture(2, 0, 10, 21, 21)
    secondEnemy.position = vector(21)
    f.runtime.captureBegin("npc", secondEnemy.object)
    f.runtime.captureEnd("npc", secondEnemy.object)
    local previousDamage = f.adapter.damage
    f.adapter.damage = function(actor, amount, byNpc, normal)
        previousDamage(actor, amount, byNpc, normal)
        -- Target.Damage can synchronously emit playerDestroyed or change scene.
        f.runtime.reset(true)
        return true
    end
    f.runtime.tick(0.1)
    check(#f.damage == 1 and f.damage[1].actor.kind == "npc",
        "synchronous reset during damage terminates the current settlement")
    check(#f.places == 0 and f.feedback == 0 and f.syncs == 0,
        "synchronous reset prevents stale placement, feedback and physics sync")
    check(f.resets == 1 and next(f.runtime.states) == nil and next(f.runtime.pairs) == nil,
        "synchronous reset does not rebuild contacts or process another enemy")

    f = fixture()
    f.warm()
    f.player.remaining = 10
    previousDamage = f.adapter.damage
    f.adapter.damage = function(actor, amount, byNpc, normal)
        previousDamage(actor, amount, byNpc, normal)
        if actor.kind == "player" and not actor.alive then f.runtime.reset(true) end
        return true
    end
    f.step(2, 0, 10, 21, 21)
    check(#f.damage == 2 and not f.player.alive and f.resets == 1,
        "playerDestroyed can synchronously reset after the player's damage call")
    check(#f.places == 0 and f.feedback == 0 and f.syncs == 0,
        "player death immediately stops correction and feedback")

    if mainSource then
        f = fixture({massOverrides = {["42"] = 1, ["modid:ship"] = 2, ["missing:ship"] = 3}})
        local hooks, events, commands, removed = {}, {}, {}, {}
        local mockGame = {config = {}}
        function mockGame.readJson() return f.config end
        function mockGame.patch(class, method, fn)
            local key = class .. "." .. method
            hooks[key] = fn
            return key
        end
        function mockGame.off(handle) removed[#removed + 1] = handle end
        function mockGame.on(name, fn) events[name] = fn end
        function mockGame.addCommand(name, fn) commands[name] = fn end
        function mockGame.saveConfig() end
        function mockGame.ship(key) return key == "modid:ship" and 43 or nil end
        local previousGame = _G.game
        local names = {"lib.adapter", "lib.runtime", "lib.geometry", "lib.balance"}
        local loaded, preloads = {}, {}
        for _, name in ipairs(names) do
            loaded[name], preloads[name] = package.loaded[name], package.preload[name]
            package.loaded[name] = nil
        end
        package.preload["lib.adapter"] = function() return {new = function() return f.adapter end} end
        package.preload["lib.runtime"] = function()
            return {new = function(...)
                local result = Runtime.new(...)
                f.mainRuntime = result
                return result
            end}
        end
        package.preload["lib.geometry"] = function() return geometry end
        package.preload["lib.balance"] = function() return balance end
        _G.game = mockGame
        local compiled, message = load(mainSource, "@scripts/main.lua")
        check(compiled ~= nil, "main.lua compiles: " .. tostring(message))
        local mainOk, failure = pcall(compiled)
        for _, name in ipairs(names) do
            package.loaded[name], package.preload[name] = loaded[name], preloads[name]
        end
        check(mainOk, "main.lua initializes against the injected runtime: " .. tostring(failure))
        near(f.mainRuntime.config.massOverrides["42"], 1, "original ship-index mass override is retained")
        near(f.mainRuntime.config.massOverrides["43"], 2, "full mod ship key resolves to its runtime index")
        check(f.mainRuntime.config.massOverrides["missing:ship"] == nil,
            "missing mod ship keys do not create invalid mass overrides")
        local shipUpdate = hooks["GoF2Remake.Flight.ShipController.Update"]
        local npcUpdate = hooks["GoF2Remake.World.NpcShip.Update"]
        local collisionUpdate = hooks["GoF2Remake.Flight.PlayerCollision.Update"]
        local solid = hooks["GoF2Remake.Flight.PlayerCollision.Solid"]
        local touches = hooks["GoF2Remake.Flight.Obstacle.Touches"]
        check(shipUpdate and npcUpdate and collisionUpdate and solid and touches, "required native hooks are installed")
        local pCalls, nCalls, collisionCalls, environmentCalls = 0, 0, 0, 0
        for frame = 1, 2 do
            f.frame = frame
            f.player.position = vector(frame == 1 and -100 or 0)
            f.enemy.position = vector(frame == 1 and 100 or 21)
            shipUpdate(function()
                pCalls = pCalls + 1
                if frame == 2 then f.player.position = vector(10) end
            end, f.player.object)
            npcUpdate(function() nCalls = nCalls + 1 end, f.enemy.object)
            if frame == 2 then
                collisionUpdate(function(self)
                    collisionCalls = collisionCalls + 1
                    local isSolid = solid(function() environmentCalls = environmentCalls + 1; return true end,
                        self, {target = nil})
                    check(isSolid == true, "environment hull solidity still comes from the original")
                    local hit, index = touches(function()
                        environmentCalls = environmentCalls + 1
                        return true, 7
                    end, {target = nil}, vector())
                    check(hit and index == 7, "environment volume contact preserves native out values")
                    local skipped = 0
                    local enemySolid = solid(function() skipped = skipped + 1; return true end,
                        self, {target = f.enemy.target})
                    check(enemySolid == false and skipped == 0, "only a captured enemy hull is delegated to the mod")
                end, f.player.object)
            end
            events.lateUpdate(0.1)
        end
        check(pCalls == 2 and nCalls == 2 and collisionCalls == 1,
            "movement and native collision originals are each called once per invocation")
        check(environmentCalls == 2, "native environment contacts are not replayed")
        check(hooks["GoF2Remake.Flight.PlayerCollision.Ram"] == nil,
            "native environment Ram damage has not been globally replaced")
        check(#f.damage == 2, "main hooks settle the real runtime once")
        local outsideCalls = 0
        local hit, index = touches(function() outsideCalls = outsideCalls + 1; return true, 9 end,
            {target = f.enemy.target}, vector())
        check(outsideCalls == 1 and hit and index == 9,
            "Obstacle.Touches keeps native behavior outside PlayerCollision.Update")
        commands.gof2collision("cap 0.25")
        near(mockGame.config.maxDamageFraction, 0.25, "valid cap command persists its value")
        commands.gof2collision("cap 0.75")
        near(mockGame.config.maxDamageFraction, 0.25, "invalid cap command cannot exceed the safety limit")
        commands.gof2collision("reset")
        check(mockGame.config.maxDamageFraction == nil, "reset removes the personal cap override")
        f.frame = 3
        f.adapter.pose = function() error("deliberate adapter failure") end
        local failureOriginalCalls = 0
        shipUpdate(function() failureOriginalCalls = failureOriginalCalls + 1 end, f.player.object)
        check(failureOriginalCalls == 1, "a capture failure still calls the movement original exactly once")
        local fallbackCalls = 0
        local fallbackSolid = solid(function() fallbackCalls = fallbackCalls + 1; return true end,
            f.player.object, {target = f.enemy.target})
        check(fallbackSolid and fallbackCalls == 1, "a runtime failure restores the enemy native collision")
        commands.gof2collision("off")
        events.scene("Station")
        check(f.resets > 0, "scene events clear runtime adapter caches")
        _G.game = previousGame
    end
    return count
end

return run
