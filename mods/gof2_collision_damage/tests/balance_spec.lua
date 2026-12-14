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
    for _,row in ipairs({{10,10},{38,74.075637020548},{57,136.085634803972},
        {90,270},{100,316.22776601684},{200,500},{400,500}}) do
        local a,b=balance.calculate(row[1],1,1,1000,1000)
        near(a,row[2],"native-derived nonlinear speed curve A "..row[1])
        near(b,row[2],"equal mass and durability have equal physical loss "..row[1])
    end
    local a,b=balance.calculate(90,4,1,4000,1000)
    near(a,4000*10*(18/500)^1.5,"heavy ship uses its own small velocity change")
    near(b,500,"light ship reaches its own durability cap")
    check(a/4000<b/1000,"lighter ship loses a larger durability fraction")
    local detail=balance.calculateDetailed(90,4,1,4000,1000)
    near(detail.lossA,18,"diagnostics expose the heavy side's normal velocity loss")
    near(detail.lossB,72,"diagnostics expose the light side's normal velocity loss")
    near(detail.requestedA,a*2,"detailed request matches the live shared multiplier")
    near(detail.requestedB,b*2,"detailed request retains the existing per-ship durability cap")
    local x,y=balance.calculate(90,1,4,1000,4000)
    near(x,b,"swapping ships swaps lighter damage");near(y,a,"swapping ships swaps heavy damage")
    a,b=balance.calculate(90,1,1,1000,3000)
    near(a,270,"own 1000 durability baseline")
    near(b,810,"own hull plus armor changes damage scale independently")
    a,b=balance.calculate(10,4,1,4000,1000)
    near(a,0,"native 5 m/s individual speed-loss floor protects heavy side")
    check(b>0,"light side still crosses individual speed-loss threshold")
    a,b=balance.calculate(100,nil,"unknown",1000,1000)
    near(a,316.22776601684,"unknown weights use one")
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
    near(c.damageMultiplier,10,"finite multiplier default")
    near(c.ramDamageMultiplier,4,"shared ram tuning bounded")
    near(c.maxDamageFraction,0.5,"own durability cap default")
    near(c.referenceSize,5,"reference size bounded");near(c.minMass,0.5,"minimum weight bounded");near(c.maxMass,4,"maximum weight bounded")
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

