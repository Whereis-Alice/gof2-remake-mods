return function(diagnostics)
    local checks = 0
    local function check(value,message) checks=checks+1; assert(value,message) end
    local function near(actual,expected,message)
        check(math.abs(actual-expected)<=0.01*math.max(1,math.abs(expected)),message)
    end

    local equal = {
        100, 1, 1, 1000, 1000, 50, 50, 10, 500, 1.5, 10, 0.5, 2,
        632.45553203368, 632.45553203368, 632.45553203368, 632.45553203368, false,
        500, 100, 32, 632, 0, 0,
        600,700,200,300,600,700,150,
        650,700,250,350,600,650,50,
    }
    local text, detail, valid = diagnostics.format(equal)
    near(detail.player.base,316.22776601684,"base formula reproduces the current collision curve")
    near(detail.enemy.base,316.22776601684,"both sides use their own velocity loss and durability")
    near(detail.player.requested,632.45553203368,"shared final x2 multiplier is included")
    near(detail.playerLoss.shield,500,"player shield loss is retained")
    near(detail.enemyLoss.armor,0,"zero armor loss is shown as a readable pool result")
    check(valid,"core request and diagnostic reconstruction agree")
    check(text:find("(Δv/500)^1.50",1,true)~=nil,"HUD text exposes the nonlinear formula")
    check(text:find("护盾不进入伤害公式",1,true)~=nil,"HUD text explains shield absorption")
    local summary=diagnostics.summary(detail)
    check(summary=="本次最终伤害（实损）：玩家 632 / 敌舰 632",
        "summary prioritizes total actual damage for each side rather than requested values")
    local configuration=diagnostics.configuration(detail)
    check(configuration:find("玩家撞前：护盾 600/700　装甲 200/300　船体 600/700　速度 150.0 m/s",1,true)~=nil,
        "player configuration lists current/maximum pools and individual speed")
    check(configuration:find("敌舰撞前：护盾 650/700　装甲 250/350　船体 600/650　速度 50.0 m/s",1,true)~=nil,
        "enemy configuration is independent from player configuration")

    -- The original event's damage arithmetic was consistent but used 207
    -- catalog hull, dropping 120 points of live reinforcement.
    local screenshot={
        49.3,1.97,2.91,367,520,29.39815573770492,19.901844262295082,10,500,1.5,10,0.5,2,
        104.6456506934041,82.58826030736134,104.6456506934041,82.58826030736134,false,
        105,0,0,0,0,82,264,280,160,160,327,327,0,0,0,0,0,462,520,100,
    }
    text,detail,valid=diagnostics.format(screenshot)
    check(valid==false and text:find("玩家代入的耐久与撞前上限不符",1,true),
        "matching requests cannot hide an incorrect player durability input")
    check(text:find("327 + 160 = 487（实际代入 367）",1,true),
        "the discrepancy states the expected sum and the value actually used")
    check(diagnostics.summary(detail)=="本次最终伤害（实损）：玩家 105 / 敌舰 82",
        "a durability mismatch must never overwrite observed losses")
    screenshot[4],screenshot[14],screenshot[16]=487,138.86221222803212,138.86221222803212
    text,detail,valid=diagnostics.format(screenshot)
    check(valid and text:find("玩家 327 + 160 = 487 / 敌舰 520 + 0 = 520",1,true),
        "a live hull and a zero-armor enemy both pass with independent maxima")
    check(diagnostics.configuration(detail):find("速度 0.0 m/s",1,true),
        "a stationary player has a valid numerical velocity")
    screenshot[37]=521
    text,detail,valid=diagnostics.format(screenshot)
    check(valid==false and text:find("敌舰代入的耐久与撞前上限不符",1,true),
        "the enemy maximum is verified independently")
    screenshot[30]=328
    text,detail,valid=diagnostics.format(screenshot)
    check(valid==false and text:find("双方代入的耐久与撞前上限不符",1,true),
        "simultaneous mismatches are reported on both sides")
    screenshot[37],screenshot[30],screenshot[31]=520,327,-1
    text,detail,valid=diagnostics.format(screenshot)
    check(valid==nil and text:find("缺少撞前速度",1,true)
        and diagnostics.configuration(detail):find("速度 未读取",1,true),
        "missing velocity is not presented as rest or a fully verified result")

    local protected = {}
    for i,value in ipairs(equal) do protected[i]=value end
    protected[18]=true; protected[16]=0
    text,detail,valid=diagnostics.format(protected)
    near(detail.player.requested,632.45553203368,"protection does not erase the formula request")
    check(valid,"native protection is separated from the formula result")
    check(text:find("原生保护期",1,true)~=nil,"HUD identifies player collision protection")
    protected[14]=5
    text,detail,valid=diagnostics.format(protected)
    check(not valid,"protection cannot hide a mismatch in the core formula request")

    local unequal = {
        38, 4, 1, 4000, 1000, 7.6, 30.4, 10, 500, 1.5, 10, 0.5, 2,
        149.9, 299.8, 149.9, 299.8, false, 0, 0, 0, 0, 0, 0,
    }
    detail=diagnostics.calculate(unequal)
    near(detail.player.requested,149.9,"larger ship keeps the existing mass weighted formula")
    near(detail.enemy.requested,299.8,"smaller ship side is independently calculated from its own durability")

    local belowFloor = {
        9, 1, 1, 1000, 1000, 4.5, 4.5, 10, 500, 1.5, 10, 0.5, 2,
        0, 0, 0, 0, false, 0, 0, 0, 0, 0, 0,
    }
    text,detail,valid=diagnostics.format(belowFloor)
    near(detail.player.requested,0,"the global speed floor yields no formula request")
    check(valid==nil and text:find("不完整",1,true),"legacy data cannot verify either hull maximum")
    check(text:find("单侧请求低于1",1,true)~=nil,"HUD shows the native submission floor")
    local slow={table.unpack(equal)}
    slow[1],slow[6],slow[7]=9,4.5,4.5
    slow[31],slow[38]=9,0
    for i=14,17 do slow[i]=0 end
    for i=19,24 do slow[i]=0 end
    text,detail,valid=diagnostics.format(slow)
    check(valid and detail.player.requested==0,"low-speed contact with complete inputs is verified")
    slow[28]=-1
    text,detail,valid=diagnostics.format(slow)
    check(valid==nil and text:find("缺少船体或装甲上限",1,true),
        "unknown armor is not interchangeable with a known zero armor maximum")

    local unreadable = {}
    for i,value in ipairs(equal) do unreadable[i]=value end
    unreadable[19],unreadable[20],unreadable[21]=-1,-1,-1
    text=diagnostics.format(unreadable)
    check(text:find("玩家实损：盾 未读取 / 甲 未读取 / 船体 未读取",1,true)~=nil,
        "unreadable native pools are not presented as zero")
    local unreadableDetail=diagnostics.calculate(unreadable)
    check(diagnostics.summary(unreadableDetail)=="本次最终伤害（实损）：玩家 未读取 / 敌舰 632",
        "unknown losses never replace the missing total with requested damage")
    local absentConfig=diagnostics.calculate(belowFloor)
    check(diagnostics.configuration(absentConfig):find("护盾 未读取/未读取",1,true)~=nil,
        "old event data does not fabricate zero configuration values")
    return checks
end
