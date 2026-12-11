-- Offline Lua 5.2 checks with the real lib.camera and lib.zoom modules.
-- A third argument containing main.lua also exercises its installed hooks.
local function run(Camera,zoom,mainSource)
    local checks=0
    local function check(ok,message) checks=checks+1; assert(ok,message) end
    local function near(a,b,message)
        check(math.abs(a-b)<=1e-9*math.max(1,math.abs(b)),message)
    end
    local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
    local function copy(a) return v(a.x,a.y,a.z) end
    local function eq(a,b) return a and b and math.abs(a.x-b.x)<1e-8 and math.abs(a.y-b.y)<1e-8 and math.abs(a.z-b.z)<1e-8 end
    local function fixture(changes)
        local config=zoom.sanitize({})
        config.enabled=true; config.rememberShips=true; config.resetOnMiddleClick=true
        for k,value in pairs(changes or {}) do config[k]=value end
        local f={config=config,storage={profiles={}},frame=1,dt=1/60,wheelSteps=0,
            rawReads=0,clickReads=0,setOffsets={},setFars={},saves=0,resets=0,logs={},
            scene="Space",mode="none",paused=false,freeLook=false}
        f.ship={name="player"}
        f.chase={offset=v(0,10,-100),look=v(0,2,0),far=10000,profile="stock:1",allowed=true,
            hull={center=v(0,0,0),half=v(10,5,10)}}
        local A={}
        f.A=A
        function A.allowed(chase)
            return f.scene=="Space" and f.mode=="none" and not f.paused and not f.freeLook
                and chase==f.chase and chase.allowed
        end
        function A.inputShipAllowed(ship) return ship==f.ship and A.allowed(f.chase) end
        function A.camera()
            if f.scene~="Space" or f.mode~="none" then return nil end
            return f.chase
        end
        function A.profile(chase) return chase.profile end
        function A.offset(chase) return copy(chase.offset) end
        function A.look(chase) return copy(chase.look) end
        function A.hull(chase) return chase.hull end
        function A.far(chase) return chase.far end
        function A.setFar(chase,value)
            f.setFars[#f.setFars+1]=value; chase.far=value
        end
        function A.setOffset(chase,value)
            f.setOffsets[#f.setOffsets+1]=copy(value)
            if f.failOffsetBefore then f.failOffsetBefore=false; error("synthetic setter before assignment") end
            chase.offset=copy(value)
            if f.failOffsetAfter then f.failOffsetAfter=false; error("synthetic setter after assignment") end
        end
        function A.frame() return f.frame end
        function A.dt() return f.dt end
        function A.rawWheel() f.rawReads=f.rawReads+1; return f.wheelSteps end
        function A.resetClick() f.clickReads=f.clickReads+1; return f.middleClick==true end
        function A.persist()
            if f.failSave then error("synthetic persistence failure") end
            f.saves=f.saves+1
        end
        function A.reset() f.resets=f.resets+1 end
        function A.log(text) f.logs[#f.logs+1]=text end
        f.C=Camera.new(A,config,f.storage,zoom); f.C.ready=true
        f.nativeCalls=0; f.seen={}
        function f.original(chase)
            f.nativeCalls=f.nativeCalls+1
            f.seen[#f.seen+1]={offset=copy(chase.offset),look=copy(chase.look),far=chase.far}
            return "native",nil,true
        end
        function f.tick(frame,wheel,advance)
            f.frame=frame; f.wheelSteps=wheel or 0
            return f.C.wrap(f.original,f.chase,advance~=false)
        end
        return f
    end

    local f=fixture()
    local base,look=copy(f.chase.offset),copy(f.chase.look)
    local result,second,third=f.tick(1,0)
    check(result=="native" and second==nil and third==true,"camera wrapper preserves native return tuple")
    check(f.nativeCalls==1,"camera original is called exactly once")
    check(eq(f.seen[1].offset,base),"neutral scale supplies original camera offset")
    check(eq(f.chase.offset,base),"neutral wrapper restores raw camera offset")
    check(eq(f.chase.look,look),"camera look point remains unchanged")
    check(f.rawReads==1 and f.clickReads==1,"active advance reads each input source once")
    check(f.saves==0 and not f.C.pending,"neutral frames do not save settings")

    f=fixture()
    f.tick(1,-2)
    local expectedGoal=math.exp(0.24)
    near(f.C.states[f.chase].goal,expectedGoal,"wheel adjusts target distance")
    near(f.C.states[f.chase].current,1+(expectedGoal-1)*(1-math.exp(-10/60)),"wheel target is smoothly applied")
    check(f.seen[1].offset.z<-100,"pulling back places native chase farther away")
    check(eq(f.chase.offset,v(0,10,-100)),"scaled native offset is restored after each call")
    near(f.storage.profiles["stock:1"],expectedGoal,"per-ship profile stores target scale")
    check(f.C.pending and f.saves==0,"wheel profile saves are debounced")
    local current=f.C.states[f.chase].current
    f.tick(1,-2)
    check(f.rawReads==1 and f.clickReads==1,"repeated same-frame updates do not consume wheel again")
    near(f.C.states[f.chase].goal,expectedGoal,"same-frame target is not multiplied twice")
    near(f.C.states[f.chase].current,current,"same-frame smoothing is not advanced twice")
    f.tick(1,-3,false)
    check(f.rawReads==1,"Snap does not consume the wheel")
    near(f.C.states[f.chase].current,current,"Snap does not advance smoothing")
    for i=2,24 do f.tick(i,0) end
    check(f.saves==1 and not f.C.pending,"settled wheel input is flushed after debounce")
    check(eq(f.chase.offset,v(0,10,-100)),"repeated updates cannot accumulate zoom into raw offset")
    check(f.seen[#f.seen].offset.z>-100*expectedGoal-1,"repeated zoom never exponentiates the already scaled offset")

    f=fixture()
    f.storage.profiles["stock:1"]=3
    f.tick(1,0)
    near(f.C.states[f.chase].current,3,"existing ship profile is applied on first camera frame")
    near(f.seen[1].offset.z,-300,"saved profile scales raw baseline once")
    check(f.C.setScale(4),"valid direct scale is accepted")
    near(f.storage.profiles["stock:1"],4,"direct setting updates profile")
    f.C.flush()
    check(f.saves==1,"direct setting can be flushed immediately")
    check(not f.C.setScale(0/0) and not f.C.setScale(math.huge) and not f.C.setScale(13),"invalid direct scale is rejected")
    near(f.C.states[f.chase].goal,4,"invalid commands do not alter goal")
    check(f.C.resetScale(),"reset scale accepted in flight")
    near(f.C.states[f.chase].goal,1,"reset returns target to native scale")
    near(f.storage.profiles["stock:1"],1,"reset is remembered per ship")
    f.C.flush(); check(f.saves==2,"reset persists changed profile")
    f.scene="Station"
    check(not f.C.setScale(2) and not f.C.resetScale(),"camera commands cannot change profiles while docked")
    f.scene="Space"; f.mode="client"
    check(not f.C.setScale(2) and not f.C.resetScale(),"camera commands cannot change profiles in multiplayer")

    f=fixture()
    f.C.setScale(2); f.C.flush()
    f.chase.profile="mod:huge"
    f.tick(1,0)
    near(f.C.states[f.chase].current,1,"new ship profile starts at native scale")
    f.C.setScale(5); f.C.flush()
    near(f.storage.profiles["stock:1"],2,"changing ships retains old profile")
    near(f.storage.profiles["mod:huge"],5,"mod ship has independent profile")
    f.chase.profile="stock:1"; f.tick(2,0)
    near(f.C.states[f.chase].current,2,"returning to a ship restores its own preference")
    f.C.resetScene()
    check(next(f.C.states)==nil and next(f.C.inside)==nil and f.C.inputContext==nil,"scene reset clears transient camera/input state")
    check(f.resets==1,"scene reset also resets adapter caches")
    f.tick(3,0)
    near(f.C.states[f.chase].current,2,"scene reset preserves per-ship configuration")
    f.C.setScale(3); f.C.resetScene()
    check(f.saves==3 and not f.C.pending,"scene change flushes a pending preference")
    f=fixture({rememberShips=false})
    f.storage.profiles["stock:1"]=6; f.tick(1,-1)
    check(f.C.states[f.chase].current<2,"disabled remember mode ignores previously saved profile")
    check(not f.C.pending and f.saves==0 and f.storage.profiles["stock:1"]==6,"disabled remember mode does not modify saved profiles")

    f=fixture()
    f.tick(1,-2)
    current=f.C.states[f.chase].current
    local reads=f.rawReads
    f.paused=true; f.tick(2,-8)
    check(f.rawReads==reads,"paused camera does not consume wheel")
    near(f.C.states[f.chase].current,current,"pause does not advance zoom")
    f.paused=false; f.freeLook=true; f.tick(3,-8)
    check(f.rawReads==reads,"native free look does not consume the dolly wheel")
    near(f.C.states[f.chase].current,current,"native free look does not advance dolly")
    f.freeLook=false; f.dt=0; f.tick(4,-8)
    check(f.rawReads==reads,"zero-dt frame does not read wheel")
    near(f.C.states[f.chase].current,current,"zero-dt frame freezes smoothing")
    f.dt=1/60; f.C.ready=false; f.tick(5,-8)
    check(f.rawReads==reads,"unready camera leaves wheel native")
    check(eq(f.seen[#f.seen].offset,f.chase.offset),"unready camera uses the raw native offset")
    f.C.ready=true; f.C.config.enabled=false; f.tick(6,-8)
    check(f.rawReads==reads,"disabled mod does not consume wheel")

    f=fixture()
    local wheelCalls=0
    local function nativeWheel(mouse) wheelCalls=wheelCalls+1; check(mouse=="mouse","native wheel argument preserved"); return 2.5 end
    near(f.C.wheel(nativeWheel,"mouse"),2.5,"wheel outside ship input is passed through")
    local result1,result2=f.C.withInput(function(ship)
        check(ship==f.ship and f.C.inputContext==ship,"ship input wrapper exposes correct context")
        return f.C.wheel(nativeWheel,"mouse"),"input"
    end,f.ship)
    check(result1==0 and result2=="input","owned flight throttle wheel is suppressed")
    check(wheelCalls==2 and f.C.inputContext==nil,"original wheel called once per read and input context restored")
    f.freeLook=true
    near(f.C.withInput(function() return f.C.wheel(nativeWheel,"mouse") end,f.ship),2.5,
        "free-look wheel keeps its native function")
    f.freeLook=false
    local previous={name="previous"}; f.C.inputContext=previous
    local inputCalls=0
    local ok=pcall(f.C.withInput,function()
        inputCalls=inputCalls+1; error("synthetic native input failure")
    end,f.ship)
    check(not ok and inputCalls==1 and f.C.inputContext==previous,"native input exception restores previous context without retry")
    f.C.inputContext=nil; f.C.ready=false
    near(f.C.withInput(function() return f.C.wheel(nativeWheel,"mouse") end,f.ship),2.5,
        "failed mod leaves native throttle wheel intact")

    f=fixture()
    f.C.setScale(3)
    local nativeChange=v(7,8,-321)
    local calls=0
    f.C.wrap(function(chase)
        calls=calls+1; chase.offset=copy(nativeChange); chase.look=v(4,5,6)
    end,f.chase,true)
    check(calls==1 and eq(f.chase.offset,nativeChange),"native changes to raw offset inside original are not overwritten")
    check(eq(f.chase.look,v(4,5,6)),"native changes to look point are retained")

    f=fixture()
    local outer,inner=0,0
    f.wheelSteps=-1
    f.C.wrap(function(chase)
        outer=outer+1
        f.C.wrap(function(nested)
            inner=inner+1
            check(nested==chase and nested.offset.z<-100,"nested Snap sees one temporarily scaled offset")
        end,chase,false)
    end,f.chase,true)
    check(outer==1 and inner==1 and f.rawReads==1,"nested camera methods run once without recursive zoom")
    check(eq(f.chase.offset,v(0,10,-100)) and f.C.inside[f.chase]==nil,"nested calls restore raw offset and reentry guard")

    f=fixture()
    f.chase.far=100; f.tick(1,-1)
    check(f.chase.far>100 and f.C.states[f.chase].appliedFar==f.chase.far,"far clip remains extended after camera callback for rendering")
    local far=f.chase.far
    f.C.config.enabled=false; f.tick(2,0)
    near(f.chase.far,100,"disabling restores owned original far clip")
    check(f.C.states[f.chase].appliedFar==nil,"restored far clip releases ownership")
    f=fixture()
    f.chase.far=100; f.tick(1,-1)
    f.chase.far=7654
    f.C.config.enabled=false; f.tick(2,0)
    near(f.chase.far,7654,"external far-clip changes are not overwritten when disabling")
    f=fixture()
    f.chase.far=100; f.tick(1,-1)
    f.chase.far=7654; f.tick(2,0)
    near(f.C.states[f.chase].baseFar,7654,"external native far clip becomes the new baseline")
    f.C.resetScene(); near(f.chase.far,7654,"scene restoration keeps the external baseline")
    f=fixture()
    f.chase.far=100; f.tick(1,-1)
    local failedCalls=0
    ok=pcall(f.C.wrap,function()
        failedCalls=failedCalls+1; error("synthetic native camera failure")
    end,f.chase,true)
    check(not ok and failedCalls==1,"native camera error propagates without retry")
    check(eq(f.chase.offset,v(0,10,-100)) and f.C.inside[f.chase]==nil,"camera error restores temporary offset and guard")
    near(f.chase.far,100,"camera error restores owned far clip")

    for _,mode in ipairs({"failOffsetBefore","failOffsetAfter"}) do
        f=fixture(); f[mode]=true; f.wheelSteps=-2
        f.C.wrap(f.original,f.chase,true)
        check(f.nativeCalls==1,"setter failure invokes native camera exactly once: "..mode)
        check(not f.C.ready and f.C.errors==1,"setter failure disables mod: "..mode)
        check(eq(f.chase.offset,v(0,10,-100)) and eq(f.seen[1].offset,v(0,10,-100)),
            "setter failure recovers original baseline: "..mode)
        check(f.C.inputContext==nil and next(f.C.states)==nil,"setter failure releases transient ownership: "..mode)
    end

    f=fixture()
    f.chase.offset=v(0,0,-500); f.chase.look=v(0,0,0)
    f.chase.hull={center=v(0,0,0),half=v(1000,1000,1000)}
    f.tick(1,10)
    near(f.C.states[f.chase].current,2.041,"large hull enforces conservative closest distance")
    check(f.seen[1].offset.z<=-1020,"closest camera remains outside expanded large hull")
    check(eq(f.chase.offset,v(0,0,-500)),"hull protection does not alter native baseline")
    f=fixture()
    f.storage.profiles["stock:1"]=2
    f.chase.offset=v(0,1000,-10000); f.chase.look=v(0,200,0)
    f.chase.hull={center=v(0,0,0),half=v(1000,1000,1000)}
    f.tick(1,0)
    near(f.seen[1].offset.z,-20000,"large mod ship preserves relative distance preference")
    near(f.seen[1].offset.y,1800,"large mod ship keeps original look anchor")
    check(f.chase.far>20000,"large ship zoom extends far plane sufficiently")

    -- Unity's Vector3 and Camera fields store float32, while Lua arithmetic
    -- uses doubles. These values deliberately exceed the old epsilon checks.
    local function float32(n)
        if n==0 then return 0 end
        local sign=n<0 and -1 or 1
        local mantissa,exponent=math.frexp(math.abs(n))
        local rounded=math.floor(mantissa*16777216+0.5)
        return sign*math.ldexp(rounded,exponent-24)
    end
    local function vector32(a) return v(float32(a.x),float32(a.y),float32(a.z)) end
    f=fixture()
    f.chase.offset=vector32(v(23.45678,456.123456,-45678.123456))
    f.chase.look=vector32(v(5.4321,20.34567,-250.123456))
    f.storage.profiles["stock:1"]=5.73
    base,look=copy(f.chase.offset),copy(f.chase.look)
    local desired=zoom.offset(base,look,5.73)
    local applied32=vector32(desired)
    check(math.abs(desired.z-applied32.z)>1e-5,"large vector float32 rounding exceeds prior ownership epsilon")
    function f.A.setOffset(chase,value)
        f.setOffsets[#f.setOffsets+1]=copy(value)
        chase.offset=vector32(value)
    end
    f.tick(1,0)
    check(eq(f.seen[1].offset,applied32),"native chase receives quantized large zoom offset")
    check(eq(f.chase.offset,base),"first large float32 camera frame restores original baseline")
    f.tick(2,0)
    check(eq(f.seen[2].offset,applied32),"second large float32 frame does not zoom the prior applied offset")
    check(eq(f.chase.offset,base) and f.nativeCalls==2,"large float32 baseline remains stable across frames")
    check(eq(f.chase.look,look),"large float32 zoom leaves original look point intact")

    f=fixture()
    f.chase.offset=v(0,0,-float32(12345.67)); f.chase.look=v(0,0,0)
    f.chase.far=float32(500000.03)
    f.storage.profiles["stock:1"]=8.3
    local baseFar=f.chase.far
    local theoreticalFar=baseFar+math.abs(f.chase.offset.z)*(8.3-1)
    check(math.abs(float32(theoreticalFar)-theoreticalFar)>0.01,"large far-plane float32 rounding exceeds prior ownership epsilon")
    function f.A.setFar(chase,value)
        f.setFars[#f.setFars+1]=value; chase.far=float32(value)
    end
    f.tick(1,0)
    local firstAppliedFar=f.chase.far
    check(firstAppliedFar>500000 and firstAppliedFar==float32(theoreticalFar),"large far clip is quantized while retaining required reach")
    near(f.C.states[f.chase].appliedFar,firstAppliedFar,"far ownership records read-back float32 rather than requested double")
    f.tick(2,0)
    near(f.C.states[f.chase].baseFar,baseFar,"second far-plane frame does not mistake owned rounding for an external baseline")
    near(f.chase.far,firstAppliedFar,"large far-plane extension cannot accumulate across frames")
    f.C.config.enabled=false; f.tick(3,0)
    near(f.chase.far,baseFar,"disabling restores original float32 far plane above five hundred kilometres")
    check(f.C.states[f.chase].appliedFar==nil,"disabled large far plane releases ownership")

    f=fixture()
    f.storage.profiles["stock:1"]=2
    function f.A.distance() return 320 end
    baseFar=f.chase.far
    f.tick(1,0)
    near(f.seen[1].offset.z,-200,"actual-distance correction leaves requested dolly offset unchanged")
    near(f.chase.far,baseFar+320-math.sqrt(10100),"far clip preserves original scene reach from actual distance beyond offset length")
    check(f.chase.far>=320+math.sqrt(225)*2+1000,"far clip covers actual camera-to-ship distance and hull extent")
    f.C.config.enabled=false; f.tick(2,0)
    near(f.chase.far,baseFar,"actual-distance extension restores original plane when disabled")

    f=fixture()
    f.chase.far=float32(500000.03)
    f.storage.profiles["stock:1"]=2
    function f.A.distance() return float32(450000.125) end
    function f.A.setFar(chase,value) chase.far=float32(value) end
    baseFar=f.chase.far
    f.tick(1,0)
    local actual=f.A.distance()
    local baselineLength=math.sqrt(10100)
    check(f.chase.far>actual+1000,"quantized far plane covers enormous actual camera distance")
    near(f.C.states[f.chase].baseFar,baseFar,"actual distance does not overwrite native far baseline")
    check(math.abs(f.chase.far-(baseFar+actual-baselineLength))<=0.0625,
        "quantized far plane retains original scene range within a float32 ULP")
    f.tick(2,0)
    near(f.C.states[f.chase].baseFar,baseFar,"enormous actual-distance extension retains baseline on following frame")
    f.C.resetScene()
    near(f.chase.far,baseFar,"scene reset restores enormous actual-distance extension")

    f=fixture()
    f.C.setScale(2); f.failSave=true; f.C.flush()
    check(f.C.pending and #f.logs==1,"failed persistence retains pending setting for retry")
    f.failSave=false; f.C.flush()
    check(not f.C.pending and f.saves==1,"pending configuration can be retried")
    f=fixture({resetOnMiddleClick=true})
    f.storage.profiles["stock:1"]=3; f.middleClick=true; f.tick(1,-8)
    near(f.C.states[f.chase].goal,1,"middle click resets instead of consuming simultaneous scroll")
    f=fixture({resetOnMiddleClick=false})
    f.storage.profiles["stock:1"]=3; f.middleClick=true; f.tick(1,0)
    near(f.C.states[f.chase].goal,3,"disabled middle-click reset retains distance")

    -- Different Lua wrappers can represent the same Unity camera. State must
    -- follow its Unity instance id rather than the wrapper table identity.
    f=fixture({rememberShips=false})
    f.chase.instanceId=77
    function f.A.id(object) return object.instanceId end
    function f.A.allowed(object) return object.instanceId==77 end
    function f.A.profile() return "stock:1" end
    function f.A.offset() return copy(f.chase.offset) end
    function f.A.look() return copy(f.chase.look) end
    function f.A.hull() return f.chase.hull end
    function f.A.far() return f.chase.far end
    function f.A.setOffset(_,offset) f.chase.offset=copy(offset) end
    function f.A.setFar(_,far) f.chase.far=far end
    local wrapper1,wrapper2={instanceId=77},{instanceId=77}
    f.wheelSteps=-1
    f.C.wrap(function() end,wrapper1,true)
    local firstGoal=f.C.states[77].goal
    f.frame=2
    f.C.wrap(function() end,wrapper2,true)
    near(f.C.states[77].goal,zoom.step(firstGoal,-1,f.config),"new wrapper retains the same camera zoom state")
    local states=0; for _ in pairs(f.C.states) do states=states+1 end
    check(states==1 and f.C.states[77].chase==wrapper2,"one Unity id keeps one live camera state")
    check(eq(f.chase.offset,v(0,10,-100)),"wrapper replacement still restores the native offset")

    if mainSource then
        local function loadMain(f,failMethod)
            local previousGame=_G.game
            local previousLoaded,previousPreload={},{}
            for _,name in ipairs({"lib.adapter","lib.camera","lib.zoom"}) do
                previousLoaded[name]=package.loaded[name]; previousPreload[name]=package.preload[name]
                package.loaded[name]=nil
            end
            local hooks,signatures,events,commands,handles,removed={},{},{},{},{},{}
            local mock={config=f.storage}
            function mock.readJson() return f.config end
            function mock.patch(class,method,fn,signature)
                if method==failMethod then error("synthetic patch failure") end
                local key=class.."."..method
                hooks[key]=fn; signatures[key]=signature
                local handle={key=key}; handles[#handles+1]=handle; return handle
            end
            function mock.off(handle) removed[#removed+1]=handle end
            function mock.on(event,fn) events[event]=fn end
            function mock.addCommand(name,fn) commands[name]=fn end
            function mock.saveConfig() f.A.persist() end
            package.preload["lib.adapter"]=function() return {new=function() return f.A end} end
            package.preload["lib.camera"]=function()
                return {new=function(a,c,s,z) f.mainCamera=Camera.new(a,c,s,z); return f.mainCamera end}
            end
            package.preload["lib.zoom"]=function() return zoom end
            _G.game=mock
            local compiled,message=load(mainSource,"@scripts/main.lua")
            assert(compiled,message); compiled()
            _G.game=previousGame
            -- main closures retain game as a global, so callers temporarily
            -- restore the mock while running its registered commands/handlers.
            local function invoke(fn,...)
                local old=_G.game; _G.game=mock
                local result=table.pack(pcall(fn,...)); _G.game=old
                if not result[1] then error(result[2]) end
                return table.unpack(result,2,result.n)
            end
            for _,name in ipairs({"lib.adapter","lib.camera","lib.zoom"}) do
                package.loaded[name]=previousLoaded[name]; package.preload[name]=previousPreload[name]
            end
            return {game=mock,hooks=hooks,signatures=signatures,events=events,commands=commands,
                handles=handles,removed=removed,invoke=invoke}
        end
        f=fixture()
        local main=loadMain(f)
        local read=main.hooks["GoF2Remake.Flight.ShipController.ReadInput"]
        local wheel=main.hooks["GoF2Remake.UI.MouseWheel.Steps"]
        local late=main.hooks["GoF2Remake.Flight.ChaseCamera.LateUpdate"]
        local snap=main.hooks["GoF2Remake.Flight.ChaseCamera.Snap"]
        check(read and wheel and late and snap,"all required main hooks are installed")
        check(main.signatures["GoF2Remake.UI.MouseWheel.Steps"]=="Mouse","wheel overload is explicitly typed as Mouse")
        check(f.mainCamera.ready and #main.removed==0,"successful main setup activates camera without rollback")
        local nativeRead,nativeWheel=0,0
        local suppressed=main.invoke(read,function(ship)
            nativeRead=nativeRead+1
            return wheel(function(mouse) nativeWheel=nativeWheel+1; return 2 end,"mouse")
        end,f.ship)
        check(suppressed==0 and nativeRead==1 and nativeWheel==1,"main input path suppresses throttle wheel with native calls once")
        f.wheelSteps=-1
        main.invoke(late,f.original,f.chase)
        check(f.nativeCalls==1 and f.rawReads==1 and eq(f.chase.offset,v(0,10,-100)),"main camera hook applies temporary zoom once")
        main.invoke(snap,f.original,f.chase)
        check(f.nativeCalls==2 and f.rawReads==1,"main Snap leaves advance and wheel to LateUpdate")
        local command=main.commands.gof2camera
        check(command~=nil,"main exposes camera command")
        main.invoke(command,"scale 3")
        near(f.storage.profiles["stock:1"],3,"valid scale command persists ship preference")
        local before=f.saves
        main.invoke(command,"scale 0.01")
        near(f.storage.profiles["stock:1"],3,"out-of-range scale command does not change preference")
        check(f.saves==before,"invalid scale command does not save")
        main.invoke(command,"speed 0.2")
        near(f.storage.scrollSensitivity,0.2,"speed command stores sensitivity")
        main.invoke(command,"speed 1e309")
        near(f.storage.scrollSensitivity,0.2,"nonfinite sensitivity command is rejected")
        main.invoke(command,"reset")
        near(f.storage.profiles["stock:1"],1,"reset command restores original distance preference")
        main.invoke(command,"off")
        check(f.storage.enabled==false and not f.mainCamera.config.enabled,"off command disables mod")
        local passed=main.invoke(read,function()
            return wheel(function() return -0.5 end,"mouse")
        end,f.ship)
        near(passed,-0.5,"disabled main leaves original wheel function intact")
        main.invoke(command,"on")
        check(f.storage.enabled==true and f.mainCamera.config.enabled,"on command re-enables installed mod")
        f.scene="Station"; before=f.storage.profiles["stock:1"]
        local answer=main.invoke(command,"scale 4")
        check(type(answer)=="string" and f.storage.profiles["stock:1"]==before,"docked scale command does not write ship profile")
        main.invoke(main.events.scene,"Station")
        check(next(f.mainCamera.states)==nil and f.resets>0,"main scene callback clears camera caches")
        main.invoke(main.events.stop)
        check(not f.mainCamera.ready,"main stop callback disables zoom")

        f=fixture(); main=loadMain(f)
        f.A.notice=function(text) f.lastNotice=text end
        f.A.statusRequested=function() return true end
        f.A.blockReason=function() return "测试输入保护" end
        f.paused=true
        main.invoke(main.events.update)
        check(f.lastNotice and f.lastNotice:find("1.0.1",1,true),"single-player status shortcut displays this build")
        check(f.lastNotice:find("测试输入保护",1,true),"status shortcut displays the actual blocking condition")

        f=fixture(); main=loadMain(f)
        f.A.notice=function(text) f.lastNotice=text end
        f.A.resetClick=function() error("synthetic wrapped getter failure") end
        late=main.hooks["GoF2Remake.Flight.ChaseCamera.LateUpdate"]
        main.invoke(late,f.original,f.chase)
        check(f.nativeCalls==1,"pre-placement failure falls back to native once")
        check(not f.mainCamera.ready and f.mainCamera.errors>0,"wrapper failure explicitly disables interception")
        check(f.lastNotice and f.lastNotice:find("F8",1,true),"failure has a single-player diagnostic hint")
        read=main.hooks["GoF2Remake.Flight.ShipController.ReadInput"]
        wheel=main.hooks["GoF2Remake.UI.MouseWheel.Steps"]
        passed=main.invoke(read,function()
            return wheel(function() return -0.5 end,"mouse")
        end,f.ship)
        near(passed,-0.5,"after failure the wheel is no longer swallowed by an inactive camera")
        check(eq(f.chase.offset,v(0,10,-100)),"failed camera guard leaves the native offset intact")

        for _,method in ipairs({"ReadInput","Steps","LateUpdate","Snap"}) do
            f=fixture()
            main=loadMain(f,method)
            check(not f.mainCamera.ready,"any required patch failure leaves module unready: "..method)
            check(#main.removed==#main.handles and #main.handles==3,"partial setup removes every installed hook: "..method)
            check(#f.logs>=2,"patch failure reports native fallback: "..method)
        end
    end
    return checks
end
return run
