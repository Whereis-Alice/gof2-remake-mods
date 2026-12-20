-- Pure numeric checks for the native-derived momentum / durability curve.
return function(balance)
    local count=0
    local function check(ok,message) count=count+1;assert(ok,message) end
    local function near(a,b,message) check(math.abs(a-b)<=1e-9*math.max(1,math.abs(b)),message) end
    local function zero(speed,message)
        local a,b=balance.calculate(speed,1,1,1000,1000)
        near(a,0,message.." A");near(b,0,message.." B")
    end
    for _,speed in ipairs({-100,0,9.999,math.huge,-math.huge}) do zero(speed,"no closing impact") end
    zero(0/0,"NaN speed");zero(nil,"missing speed");zero("100","nonnumeric speed")
    for _,row in ipairs({{10,1},{38,7.4075637020548},{57,13.6085634803972},
        {90,27},{100,31.622776601684},{200,89.442719099992},{400,252.98221281347},
        {629,498.85688228188},{630,500}}) do
        local a,b=balance.calculate(row[1],1,1,1000,1000)
        near(a,row[2],"native-derived nonlinear speed curve A "..row[1])
        near(b,row[2],"equal mass and durability have equal physical loss "..row[1])
    end
    local a,b=balance.calculate(90,4,1,4000,1000)
    near(a,4000*(18/500)^1.5,"heavy ship uses its own small velocity change")
    near(b,1000*(72/500)^1.5,"light ship absorbs the larger velocity change")
    check(a/4000<b/1000,"lighter ship loses a larger durability fraction")
    local detail=balance.calculateDetailed(90,4,1,4000,1000)
    near(detail.lossA,18,"diagnostics expose the heavy side's normal velocity loss")
    near(detail.lossB,72,"diagnostics expose the light side's normal velocity loss")
    near(detail.requestedA,a*2,"detailed request matches the live shared multiplier")
    near(detail.requestedB,b*2,"detailed request uses the same final multiplier for the light ship")
    local x,y=balance.calculate(90,1,4,1000,4000)
    near(x,b,"swapping ships swaps lighter damage");near(y,a,"swapping ships swaps heavy damage")
    a,b=balance.calculate(90,1,1,1000,3000)
    near(a,27,"own 1000 durability baseline")
    near(b,81,"own hull plus armor changes damage scale independently")
    a,b=balance.calculate(10,4,1,4000,1000)
    near(a,0,"native 5 m/s individual speed-loss floor protects heavy side")
    check(b>0,"light side still crosses individual speed-loss threshold")
    a,b=balance.calculate(100,nil,"unknown",1000,1000)
    near(a,31.622776601684,"unknown weights use one")
    near(b,a,"unknown weights preserve symmetry")
    for _,health in ipairs({0,-1,math.huge}) do
        a,b=balance.calculate(100,1,1,health,1000)
        near(a,0,"invalid durability blocks impact A");near(b,0,"invalid durability blocks impact B")
    end
    a,b=balance.calculate(100,1,1,nil,1000)
    near(a,0,"unknown durability never invents damage");near(b,0,"both baselines must be valid")
    a,b=balance.calculate(1e308,4,4,1e308,1000)
    near(a,5e307,"extreme speed and HP remain finite");near(b,500,"each side respects own cap")
    a,b=balance.calculate(2000,4,1,4000,1000,{maxDamageFraction=0.25})
    near(a,1000,"custom cap uses each ship's durability A");near(b,250,"custom cap B")
    a,b=balance.calculate(2000,1,1,1000,1000,{maxDamageFraction=99})
    near(a,500,"cap cannot exceed fifty percent");near(b,500,"same bounded physical cap B")
    local c=balance.sanitizeConfig({minSpeed=-1,damageDivisor=0,exponent=0/0,damageMultiplier=math.huge,
        ramDamageMultiplier=100,maxDamageFraction=math.huge,referenceSize=-20,minMass=-2,maxMass=200})
    near(c.minSpeed,5,"minimum closing threshold bounded")
    near(c.damageDivisor,250,"invalid divisor bounded")
    near(c.exponent,1.5,"nonlinear native exponent default")
    near(c.damageMultiplier,1,"invalid tuning falls back to the rebalanced curve")
    near(c.ramDamageMultiplier,4,"shared ram tuning bounded")
    near(c.maxDamageFraction,0.5,"own durability cap default")
    near(c.referenceSize,5,"reference size bounded");near(c.minMass,0.5,"minimum weight bounded");near(c.maxMass,4,"maximum weight bounded")
    -- Reproduce the three logged speeds. The log did not provide weights,
    -- so use equal weights first, then test the allowed mass range below.
    local previous=0
    for _,row in ipairs({
        {240,114.51854445460,122.27852795974},
        {279,143.53746164665,153.26381941737},
        {332,186.32283450175,198.94840644951},
        {360,210.384,224.64},
        {450,294.02057836145,313.94394404097},
        {540,386.50008753427,412.69003186411},
    }) do
        local speed=row[1]
        local old=balance.calculateDetailed(speed,1,1,487,520,{damageMultiplier=10})
        local d=balance.calculateDetailed(speed,1,1,487,520)
        check(old.requestedA==487 and old.requestedB==520,"former cap for equal weights at "..speed)
        near(d.requestedA,row[2],"pilot request at "..speed)
        near(d.requestedB,row[3],"enemy request at "..speed)
        check(d.requestedA>previous and d.requestedA<487 and d.requestedB<520,"distinct uncapped impacts at "..speed)
        previous=d.requestedA
    end
    local capSpeed=1000*0.5^(2/3)
    local below=balance.calculateDetailed(capSpeed-.001,1,1,487,520)
    local above=balance.calculateDetailed(capSpeed+.001,1,1,487,520)
    check(below.requestedA<487 and below.requestedB<520,"just below equal-weight cap")
    check(above.requestedA==487 and above.requestedB==520,"both sides still cap at extreme speed")
    for _,mass in ipairs({.5,1,1.97,2.91,4}) do
        for _,other in ipairs({.5,1,1.97,2.91,4}) do
            local lastA,lastB=0,0
            for _,speed in ipairs({5,10,50,100,240,279,332,360,450,540,630,900,1200}) do
                local d=balance.calculateDetailed(speed,mass,other,487,520)
                local reversed=balance.calculateDetailed(speed,other,mass,520,487)
                near(d.requestedA,reversed.requestedB,"pilot and enemy use the same curve")
                near(d.requestedB,reversed.requestedA,"role reversal preserves both requests")
                near(d.lossA+d.lossB,speed,"normal speed losses sum to closure")
                check(d.requestedA>=lastA and d.requestedB>=lastB,"monotonic requests by speed")
                check(d.requestedA<=487 and d.requestedB<=520,"no request exceeds its own structural durability")
                if speed<=332 then
                    check(d.requestedA<487 and d.requestedB<520,"no full-durability request up to 332 m/s")
                end
                lastA=d.requestedA;lastB=d.requestedB
            end
        end
    end
    local original={minSpeed=20};c=balance.sanitizeConfig(original);c.minSpeed=30
    near(original.minSpeed,20,"configuration remains immutable")
    a,b=balance.calculate(19,1,1,1000,1000,original)
    near(a,0,"custom threshold A");near(b,0,"custom threshold B")
    local cube={center={0,0,0},size={20,20,20}}
    near(balance.massFromBoxes({cube}),1,"twenty metre reference cube")
    near(balance.massFromBoxes({cube,cube,cube}),1,"duplicate boxes do not add weight")
    near(balance.massFromBoxes({{centre={x=0,y=0,z=0},half={x=10,y=10,z=10}}}),1,"named centre and half")
    near(balance.massFromBoxes({{center={-5,0,0},size={10,20,20}},{center={5,0,0},size={10,20,20}}}),1,"adjacent slices enclose one hull")
    near(balance.massFromBoxes({{size={40,40,40}}}),2,"double linear scale doubles weight")
    near(balance.massFromBoxes({{size={1000,1000,1000}}}),4,"giant weight cap")
    near(balance.massFromBoxes({{size={1,1,1}}}),0.5,"tiny weight floor")
    near(balance.massFromBoxes({{size={10,20,40}}}),1,"all hull dimensions contribute")
    near(balance.massFromBoxes(nil),1,"missing geometry");near(balance.massFromBoxes({}),1,"empty geometry")
    near(balance.massFromBoxes({{size={0,20,20}},{size={-20,20,20}},{size={math.huge,20,20}}}),1,"invalid geometry")
    near(balance.massFromBoxes({{size={1e200,1e200,1e200}}}),4,"huge dimensions avoid overflow")
    near(balance.massFromBoxes({{size={1e-200,1e-200,1e-200}}}),0.5,"tiny dimensions avoid underflow")
    near(balance.massFromBoxes({cube},{referenceSize=10}),2,"configurable weight reference")
    return count
end

