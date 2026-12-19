-- Read-only reconstruction of gof2_collision_damage's manual-hit formula.
local M = {}

local function finite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

local function num(value)
    if not finite(value) then return 0 end
    return value
end

local function cleanLoss(value)
    if not finite(value) or value < 0 then return "未读取" end
    return string.format("%.0f", value)
end

local function lossTotal(loss)
    if not finite(loss.shield) or loss.shield < 0
        or not finite(loss.armor) or loss.armor < 0
        or not finite(loss.hull) or loss.hull < 0 then return nil end
    return loss.shield + loss.armor + loss.hull
end

local function side(speed, ownMass, otherMass, health, delta, minSpeed, divisor, exponent,
    multiplier, capFraction, finalMultiplier, damageEnabled)
    local expectedDelta = speed * otherMass / math.max(0.000001, ownMass + otherMass)
    local base = 0
    if damageEnabled and speed >= minSpeed and delta >= 5 and health > 0 then
        base = math.min(health * capFraction,
            health * multiplier * (delta / divisor) ^ exponent)
    end
    return {
        expectedDelta = expectedDelta,
        base = base,
        requested = math.min(health, base * finalMultiplier),
    }
end

-- Values are fixed-order scalar fields emitted by core mod 1.2.3:
-- speed, playerMass, enemyMass, playerH, enemyH, playerDv, enemyDv,
-- minSpeed, divisor, exponent, damageMultiplier, baseCapFraction,
-- finalMultiplier, playerFormulaRequest, enemyFormulaRequest,
-- playerSubmitted, enemySubmitted, playerProtected,
-- playerShield, playerArmor, playerHull, enemyShield, enemyArmor, enemyHull.
-- Core 1.2.4 appends (per side, player first): pre-impact shield/maxShield,
-- armor/maxArmor, hull/maxHull, and flight speed in m/s. First 24 unchanged.
function M.calculate(values)
    if type(values) ~= "table" then values = {} end
    local speed = math.max(0, num(values[1]))
    local playerMass = math.max(0.000001, num(values[2]))
    local enemyMass = math.max(0.000001, num(values[3]))
    local playerH, enemyH = math.max(0, num(values[4])), math.max(0, num(values[5]))
    local playerDv, enemyDv = math.max(0, num(values[6])), math.max(0, num(values[7]))
    local minSpeed = math.max(0, num(values[8]))
    local divisor = math.max(0.000001, num(values[9]))
    local exponent = math.max(0, num(values[10]))
    local multiplier = math.max(0, num(values[11]))
    local capFraction = math.max(0, num(values[12]))
    local finalMultiplier = math.max(0, num(values[13]))
    local eligible = playerH > 0 and enemyH > 0
    local player = side(speed, playerMass, enemyMass, playerH, playerDv,
        minSpeed, divisor, exponent, multiplier, capFraction, finalMultiplier, eligible)
    local enemy = side(speed, enemyMass, playerMass, enemyH, enemyDv,
        minSpeed, divisor, exponent, multiplier, capFraction, finalMultiplier, eligible)
    return {
        speed=speed, playerMass=playerMass, enemyMass=enemyMass,
        playerH=playerH, enemyH=enemyH, playerDv=playerDv, enemyDv=enemyDv,
        minSpeed=minSpeed, divisor=divisor, exponent=exponent,
        multiplier=multiplier, capFraction=capFraction, finalMultiplier=finalMultiplier,
        player=player, enemy=enemy,
        playerFormulaRequest=num(values[14]), enemyFormulaRequest=num(values[15]),
        playerSubmitted=num(values[16]), enemySubmitted=num(values[17]),
        playerProtected=values[18] == true,
        playerLoss={shield=values[19],armor=values[20],hull=values[21]},
        enemyLoss={shield=values[22],armor=values[23],hull=values[24]},
        playerConfig={shield=values[25],maxShield=values[26],armor=values[27],maxArmor=values[28],
            hull=values[29],maxHull=values[30],speed=values[31]},
        enemyConfig={shield=values[32],maxShield=values[33],armor=values[34],maxArmor=values[35],
            hull=values[36],maxHull=values[37],speed=values[38]},
    }
end

function M.summary(d)
    if type(d) ~= "table" then return "本次最终伤害：玩家 未读取 / 敌舰 未读取" end
    local playerTotal, enemyTotal = lossTotal(d.playerLoss), lossTotal(d.enemyLoss)
    local playerText = playerTotal and string.format("%.0f", playerTotal) or "未读取"
    local enemyText = enemyTotal and string.format("%.0f", enemyTotal) or "未读取"
    return string.format("本次最终伤害（实损）：玩家 %s / 敌舰 %s",playerText,enemyText)
end

function M.configuration(d)
    local function row(name,c)
        c=c or {}
        local speed=finite(c.speed) and c.speed>=0 and string.format("%.1f m/s",c.speed) or "未读取"
        return string.format("%s撞前：护盾 %s/%s　装甲 %s/%s　船体 %s/%s　速度 %s",
            name,cleanLoss(c.shield),cleanLoss(c.maxShield),cleanLoss(c.armor),cleanLoss(c.maxArmor),
            cleanLoss(c.hull),cleanLoss(c.maxHull),speed)
    end
    return row("玩家",d.playerConfig).."\n"..row("敌舰",d.enemyConfig)
end

local function close(a,b)
    return math.abs(a-b) <= 1e-7 * math.max(1, math.abs(b))
end

-- Check the inputs independently. An internally consistent damage request
-- can still be wrong if it used the ship definition instead of live maxima.
local function durability(name,config,used)
    if not finite(config.maxHull) or config.maxHull<=0
        or not finite(config.maxArmor) or config.maxArmor<0 then
        return string.format("%s上限未读取（代入 %.0f）",name,used),nil
    end
    local expected=config.maxHull+config.maxArmor
    local expression=string.format("%s %.0f + %.0f = %.0f",name,config.maxHull,config.maxArmor,expected)
    if expected~=used then
        return expression..string.format("（实际代入 %.0f）",used),false
    end
    return expression,true
end

function M.format(values)
    local d = M.calculate(values)
    local p, e = d.player, d.enemy
    local playerActual = d.playerProtected and 0 or p.requested >= 1 and p.requested or 0
    local enemyActual = e.requested >= 1 and e.requested or 0
    local validation = close(playerActual,d.playerSubmitted) and close(enemyActual,d.enemySubmitted)
        and close(p.expectedDelta,d.playerDv) and close(e.expectedDelta,d.enemyDv)
        and close(p.requested,d.playerFormulaRequest) and close(e.requested,d.enemyFormulaRequest)
    local playerH,playerOk=durability("玩家",d.playerConfig,d.playerH)
    local enemyH,enemyOk=durability("敌舰",d.enemyConfig,d.enemyH)
    local verdict
    if playerOk==false or enemyOk==false then
        local affected=playerOk==false and (enemyOk==false and "双方" or "玩家") or "敌舰"
        validation=false
        verdict="未通过，"..affected.."代入的耐久与撞前上限不符"
    elseif not validation then
        verdict="未通过，速度损失、请求或提交值有差异"
    elseif not playerOk or not enemyOk then
        validation=nil
        verdict="不完整，缺少船体或装甲上限"
    elseif not finite(d.playerConfig.speed) or d.playerConfig.speed<0
        or not finite(d.enemyConfig.speed) or d.enemyConfig.speed<0 then
        validation=nil
        verdict="不完整，缺少撞前速度"
    else
        verdict="通过"
    end
    local protection = d.playerProtected and "；玩家处于原生保护期" or ""
    local text = table.concat({
        "手动撞击伤害计算",
        string.format("法向接近速度 v = %.1f m/s（总阈值 %.1f；单侧 Δv 阈值 5.0）", d.speed, d.minSpeed),
        string.format("体型权重：玩家 mP = %.2f，敌舰 mE = %.2f", d.playerMass, d.enemyMass),
        string.format("玩家 ΔvP = v×mE/(mP+mE) = %.2f m/s", d.playerDv),
        string.format("敌舰 ΔvE = v×mP/(mP+mE) = %.2f m/s", d.enemyDv),
        "耐久 H（船体上限＋装甲上限）  "..playerH.." / "..enemyH,
        string.format("基础伤害 B = min(H×%.2f, H×%.2f×(Δv/%.0f)^%.2f)", d.capFraction, d.multiplier, d.divisor, d.exponent),
        string.format("v或单侧Δv未达阈值则B=0；本次B：玩家 %.1f / 敌舰 %.1f", p.base, e.base),
        string.format("最终请求 D = min(H, B×%.2f)：玩家 %.1f / 敌舰 %.1f", d.finalMultiplier, p.requested, e.requested),
        string.format("实际提交：玩家 %.1f / 敌舰 %.1f%s", d.playerSubmitted, d.enemySubmitted, protection),
        "单侧请求低于1时不调用伤害接口，实际提交为0。",
        string.format("玩家实损：盾 %s / 甲 %s / 船体 %s", cleanLoss(d.playerLoss.shield), cleanLoss(d.playerLoss.armor), cleanLoss(d.playerLoss.hull)),
        string.format("敌舰实损：盾 %s / 甲 %s / 船体 %s", cleanLoss(d.enemyLoss.shield), cleanLoss(d.enemyLoss.armor), cleanLoss(d.enemyLoss.hull)),
        "公式复核  "..verdict,
        "护盾不进入伤害公式；原生血池按护盾→装甲→船体吸收。",
    }, "\n")
    return text, d, validation
end

return M
