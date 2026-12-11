-- The real bridge with a small CLR-shaped fake game; no Unity process needed.
local function run(Adapter)
    local count=0
    local function check(ok,message) count=count+1; assert(ok,message) end
    local function vector(x,y,z) return {x=x,y=y,z=z} end
    local function fixture()
        local f={mode="none",scene="Space",frame=15,dt=1/60,timeScale=1,wheel=-0.5,
            logs={},notices={},measureCalls=0,componentCalls=0,pointer=false,text=false,failSet=false}
        f.model={id=80}; f.root={id=81,position=vector(4,5,6)}
        f.p={id=1,isActiveAndEnabled=true,useBuiltInInput=true,inputLocked=false,
            externalControl=false,modelTumbling=false,transform=f.root,visualModel=f.model}
        f.health={Dead=false,Target={Alive=true}}
        f.nav={MenuOpen=false,Paused=false,PauseMenuOpen=false}
        f.dock={Busy=false}; f.mining={State="Idle"}
        f.free={FreeLookActive=false,FirstPersonActive=false}
        f.cam={id=2,farClipPlane=15000}
        f.chase={id=3,target=f.p,enabled=true,scriptCamera=false,firstPerson=false,
            offset=vector(0,30,-70),lookOffset=vector(0,30,-30),transform={position=vector(7,9,6)}}
        f.level={MainCamera=f.cam,Navigation=f.nav,Health=f.health,Docking=f.dock,Mining=f.mining,
            FreeLook=f.free,Cutscene=false,Leaving=false,DriveArriving=false,WarpHolds=false,
            DockedInOrbit=false,ExternalDocked=false}
        f.photo={Active=false}; f.pause={IsOpen=false,Photo=f.photo}
        f.hud={root={focusController={}},_private={pauseMenu=f.pause}}
        f.mouse={middleButton={wasPressedThisFrame=false}}
        f.keyboard={leftCtrlKey={isPressed=false},rightCtrlKey={isPressed=false},
            homeKey={wasPressedThisFrame=false},f8Key={wasPressedThisFrame=false}}
        f.bounds={center=vector(3,4,5),extents=vector(20,10,30)}
        f.ship={name="Large Mod Ship",armor=600}; f.db={}
        f.types={
            ["UnityEngine.Time"]={frameCount=f.frame,deltaTime=f.dt,timeScale=f.timeScale},
            ["GoF2Remake.Data.VrFlags"]={Enabled=false},
            ["GoF2Remake.Flight.Navigation"]={InputHalted=false,PressesBlocked=false},
            ["GoF2Remake.Flight.GameControls"]={BlocksMenus=false},
            ["GoF2Remake.Multiplayer.NetChat"]={Typing=false,JustStopped=false},
            ["GoF2Remake.Data.Session"]={ShipIndex=73},
            ["GoF2Remake.Data.Database"]={Shared=f.db},
            ["UnityEngine.InputSystem.Mouse"]={current=f.mouse},
            ["UnityEngine.InputSystem.Keyboard"]={current=f.keyboard}}
        local game={}
        function game.multiplayer() return f.mode end
        function game.scene() return f.scene end
        function game.space() return f.level end
        function game.player() return f.p end
        function game.findOne(name)
            assert(name=="GoF2Remake.UI.FlightHud")
            return f.hud
        end
        function game.field(object,key)
            if type(object)=="string" then
                local value=f.types[object]; if value and value[key]~=nil then return value[key] end
            elseif type(object)=="table" then
                local private=rawget(object,"_private")
                if private and private[key]~=nil then return private[key] end
                local value=rawget(object,key); if value~=nil then return value end
            end
            error("unavailable field "..key)
        end
        function game.call(object,method,...)
            local args={...}
            local getter=method:match("^get_(.+)$")
            if getter and type(object)=="table" then
                local props=rawget(object,"_getterValues") or object
                local value=rawget(props,getter)
                if value~=nil then return value end
            end
            if method=="GetInstanceID" then return type(object)=="table" and object.id or nil end
            if object=="GoF2Remake.UI.MouseWheel" and method=="Steps" then
                f.lastMouse=args[1]; f.wheelCalls=(f.wheelCalls or 0)+1; return f.wheel
            end
            if object==f.db and method=="Ship" then f.lastShip=args[1]; return f.ship end
            if object=="GoF2Remake.World.PlayerHull" and method=="HullBounds" then
                f.measureCalls=f.measureCalls+1; f.lastRoot=args[1]; f.lastModel=args[2]; return f.bounds
            end
            if object==f.hud and method=="PointerOverHud" then return f.pointer end
            if object=="GoF2Remake.UI.TextFieldKeys" and method=="InTextField" then
                f.lastFocused=args[1]; return f.text
            end
            if method=="WithOut" then return false,7,11 end
            error("unavailable method "..method)
        end
        function game.component(object,class)
            f.componentCalls=f.componentCalls+1
            if object==f.cam and class=="GoF2Remake.Flight.ChaseCamera" then return f.chase end
            if object==f.chase and class=="UnityEngine.Camera" then return f.cam end
            if object==f.p and class=="GoF2Remake.Flight.PlayerHealth" then return f.health end
            if object==f.p and class=="GoF2Remake.Flight.ObjectDocking" then return f.dock end
            return nil
        end
        function game.type(name)
            assert(name=="UnityEngine.Vector3")
            return {__new=function(x,y,z) return {_clr=name,x=x,y=y,z=z} end}
        end
        function game.setField(object,key,value)
            if f.failSet then error("synthetic write failure") end
            if key=="offset" then assert(value._clr=="UnityEngine.Vector3","must pass a CLR Vector3") end
            object[key]=value
        end
        function game.log(name,text) f.logs[#f.logs+1]=name..": "..text end
        function game.message(text) f.notices[#f.notices+1]=text end
        function game.saveConfig()
            if f.failPersist then error("synthetic saveConfig failure") end
            f.persistCalls=(f.persistCalls or 0)+1
        end
        f.game=game; f.adapter=Adapter.new(game)
        return f
    end
    local f=fixture(); local A=f.adapter
    check(A.camera()==f.chase,"camera comes from the local level MainCamera")
    local calls=f.componentCalls
    check(A.camera()==f.chase and f.componentCalls==calls,"camera component lookup is cached")
    check(A.frame()==15 and A.dt()==1/60,"game frame clock")
    check(A.allowed(f.chase),"ordinary single player chase camera is eligible")
    check(A.inputShipAllowed(f.p),"only the locally chased ship consumes wheel")
    check(not A.inputShipAllowed({id=500}),"other ship inputs remain original")
    check(A.field(f.hud,"pauseMenu")==f.pause,"private fields use game.field")
    check(A.field(nil,"missing",37)==37 and A.field({},"missing",41)==41,"missing fields safely return fallback")
    check(A.call({},"missing")==nil,"missing methods safely return nil")
    local result,o1,o2=A.call({},"WithOut")
    check(result==false and o1==7 and o2==11,"false return and out values are preserved")
    check(A.rawWheel()==-0.5 and f.lastMouse==f.mouse,"wheel uses the game Steps(Mouse) overload")
    f.wheel=0/0; check(A.rawWheel()==0,"NaN wheel is discarded")
    f.wheel=math.huge; check(A.rawWheel()==0,"infinite wheel is discarded")
    f.types["UnityEngine.InputSystem.Mouse"].current=nil
    check(A.rawWheel()==0 and not A.resetClick(),"no mouse needs no fabricated input")
    f.types["UnityEngine.InputSystem.Mouse"].current=f.mouse
    check(not A.resetClick(),"shortcut reset requires a fresh Home press")
    f.keyboard.homeKey.wasPressedThisFrame=true
    check(A.resetClick(),"Home reset edge does not require a flight-control modifier")
    f.keyboard.homeKey.wasPressedThisFrame=false
    check(not A.resetClick(),"held Home does not repeat reset")
    f.keyboard.leftCtrlKey.isPressed=false; f.keyboard.rightCtrlKey.isPressed=false
    f.keyboard.homeKey.wasPressedThisFrame=true
    check(A.resetClick(),"Home works with both Ctrl keys released")
    f.keyboard.f8Key.wasPressedThisFrame=true
    check(A.statusRequested(),"F8 opens single-player status without a flight-control modifier")
    f.types["GoF2Remake.Multiplayer.NetChat"].Typing=true
    check(not A.statusRequested(),"status shortcut does not interrupt text entry")
    f.types["GoF2Remake.Multiplayer.NetChat"].Typing=false
    f.types["GoF2Remake.Flight.GameControls"].BlocksMenus=true
    f.types["UnityEngine.Time"].deltaTime=0
    check(A.statusRequested(),"F8 can diagnose blocked or paused flight")
    f.hud.root.focusController.focusedElement={}; f.text=true
    check(not A.statusRequested(),"F8 does not interrupt another UI text field")
    f.hud.root.focusController.focusedElement=nil; f.text=false
    f.types["GoF2Remake.Flight.GameControls"].BlocksMenus=false
    f.types["UnityEngine.Time"].deltaTime=f.dt
    f.scene="Station"; check(not A.statusRequested(),"status shortcut belongs to flight")
    f.scene="Space"
    local indexed=0
    local control=setmetatable({_getterValues={isPressed=true,wasPressedThisFrame=true}},
        {__index=function(_,key) indexed=indexed+1; error("Cannot find control '"..key.."' as child of Button") end})
    check(A.controlPressed(control,true) and A.controlPressed(control,false),"InputControl states use reflected getters")
    check(indexed==0,"InputControl property checks never enter the child-control indexer")
    f.keyboard.homeKey=control; f.keyboard.leftCtrlKey=control
    check(A.resetClick() and indexed==0,"shortcut uses getter-only controls end to end")
    check(A.id(f.chase)==3,"camera identity comes from Unity instance id")
    check(A.profile(f.chase)=="73:Large Mod Ship" and f.lastShip==73,"profile uses actual ship index and name")
    f.ship.key="fleet:capital"; check(A.profile(f.chase)=="fleet:capital","content key wins when a build exposes it")
    f.ship.key=nil; f.types["GoF2Remake.Data.Session"].ShipIndex=nil
    check(A.profile(f.chase)==nil,"unknown ship has no shared guessed profile")
    f.types["GoF2Remake.Data.Session"].ShipIndex=73
    local hull=A.hull(f.chase)
    check(hull.center.x==3 and hull.half.z==30 and f.lastRoot==f.root and f.lastModel==f.model,"native hull bounds are passed in the player's coordinate frame")
    hull.half.z=999
    check(A.hull(f.chase).half.z==30 and f.measureCalls==1,"hull cache returns a copy and measures once")
    f.model={id=90}; f.p.visualModel=f.model
    check(A.hull(f.chase)~=nil and f.measureCalls==2,"new ship model gets fresh hull measurement")
    A.reset(); check(A.hull(f.chase)~=nil and f.measureCalls==3,"reset clears hull cache")
    A.reset(); f.bounds.extents.x=0
    check(A.hull(f.chase)==nil,"empty hull cannot create a zoom envelope")
    f.bounds.extents.x=20; f.bounds.extents.y=math.huge
    check(A.hull(f.chase)==nil,"nonfinite hull cannot create a zoom envelope")
    f.bounds.extents.y=10
    check(A.offset(f.chase).z==-70 and A.look(f.chase).y==30,"native offsets copied to pure vectors")
    A.setOffset(f.chase,vector(5,40,-100))
    check(f.chase.offset._clr=="UnityEngine.Vector3" and f.chase.offset.z==-100,"offset setter constructs a CLR Vector3")
    check(A.far(f.chase)==15000,"far plane is from same Camera component")
    A.setFar(f.chase,18000); check(f.cam.farClipPlane==18000,"far plane setter uses owning camera")
    f.failSet=true
    check(not pcall(A.setOffset,f.chase,vector(0,1,-1)),"offset write failure propagates for fail-stop")
    check(not pcall(A.setFar,f.chase,20000),"far write failure propagates for fail-stop")
    f.failSet=false
    check(not pcall(A.setOffset,f.chase,vector(0/0,1,1)),"invalid offset rejected before CLR write")
    check(not pcall(A.setFar,f.chase,-1),"invalid far plane rejected")
    A.log("ready"); A.notice("ready")
    check(#f.logs==1 and #f.notices==1,"diagnostics")
    check(A.distance(f.chase)==5,"distance reads physical world camera-to-ship positions, not offset")
    f.chase.transform.position=vector(4,5,6)
    check(A.distance(f.chase)==0,"camera at ship has a real zero distance")
    f.chase.transform.position=vector(0/0,0,0)
    check(A.distance(f.chase)==nil,"nonfinite camera position has no invented distance")
    f.chase.transform.position=vector(1e308,0,0)
    check(A.distance(f.chase)==nil,"overflowing distance has no finite false reading")
    f.chase.transform.position=vector(7,9,6)
    f.root.position=nil
    check(A.distance(f.chase)==nil and A.distance(nil)==nil,"missing physical transform has no guessed distance")
    f.root.position=vector(4,5,6)
    A.persist(); A.persist()
    check(f.persistCalls==2,"persist actually calls game.saveConfig")
    f.failPersist=true
    check(not pcall(A.persist),"saveConfig failure propagates for the core to handle")
    f.failPersist=false

    f=fixture(); A=f.adapter
    check(A.manualAllowed(f.chase),"manual configuration identifies the local flight camera")
    f.types["UnityEngine.Time"].deltaTime=0; f.types["UnityEngine.Time"].timeScale=0
    f.types["GoF2Remake.Multiplayer.NetChat"].Typing=true; f.pause.IsOpen=true
    local offset,far=f.chase.offset,f.cam.farClipPlane
    check(A.manualAllowed(f.chase),"manual configuration can be edited while paused and typing")
    check(f.chase.offset==offset and f.cam.farClipPlane==far,"manual authorization does not operate the camera")
    check(not A.allowed(f.chase),"manual configuration does not authorize automatic paused zoom")
    f.mode="host"; check(not A.manualAllowed(f.chase),"manual config rejects multiplayer")
    f.mode="none"; f.scene="Station"; check(not A.manualAllowed(f.chase),"manual config rejects station menus")
    f.scene="Space"; f.chase.target={id=777}; check(not A.manualAllowed(f.chase),"manual config rejects another ship")
    f.chase.target=f.p; f.level.MainCamera=nil
    check(not A.manualAllowed(f.chase) and not A.manualAllowed(nil),"manual config requires a real local main camera")

    f=fixture(); A=f.adapter; f.free.FreeLookActive=true
    check(not A.allowed(f.chase),"ordinary chase update does not take native FreeLook")
    check(A.allowed(f.chase,true),"Snap returning from FreeLook may see its previous mode with follow cleared")
    check(not A.allowed(f.chase,false),"false return flag does not relax native FreeLook")
    f.chase.follow={}; check(not A.allowed(f.chase,true),"returning Snap still rejects an active follow anchor")
    f.chase.follow=nil; f.chase.firstPerson=true
    check(not A.allowed(f.chase,true),"returning Snap still rejects first-person camera")
    f.chase.firstPerson=false; f.chase.scriptCamera=true
    check(not A.allowed(f.chase,true),"returning Snap still rejects script camera")
    f.chase.scriptCamera=false; f.free.FirstPersonActive=true
    check(not A.allowed(f.chase,true),"returning Snap still rejects previous first-person mode")
    f.free.FirstPersonActive=false; f.pointer=true
    check(not A.allowed(f.chase,true),"returning Snap still respects pointer over HUD")
    f.pointer=false; f.types["GoF2Remake.Multiplayer.NetChat"].Typing=true
    check(not A.allowed(f.chase,true),"returning Snap still respects chat typing")
    f.types["GoF2Remake.Multiplayer.NetChat"].Typing=false; f.photo.Active=true
    check(not A.allowed(f.chase,true),"returning Snap still respects photo mode")
    f.photo.Active=false; f.types["UnityEngine.Time"].deltaTime=0
    check(not A.allowed(f.chase,true),"returning Snap still respects paused clock")
    f.types["UnityEngine.Time"].deltaTime=1/60; f.dock.Busy=true
    check(not A.allowed(f.chase,true),"returning Snap still respects docking")
    f.dock.Busy=false; f.types["GoF2Remake.Data.VrFlags"].Enabled=true
    check(not A.allowed(f.chase,true),"returning Snap still respects VR")

    local guards={
        {"multiplayer host",function(x) x.mode="host" end},
        {"multiplayer client",function(x) x.mode="client" end},
        {"station shop",function(x) x.scene="Station" end},
        {"menu",function(x) x.scene="MainMenu" end},
        {"paused game",function(x) x.types["UnityEngine.Time"].deltaTime=0 end},
        {"nonfinite game time",function(x) x.types["UnityEngine.Time"].deltaTime=0/0 end},
        {"time scale zero",function(x) x.types["UnityEngine.Time"].timeScale=0 end},
        {"VR",function(x) x.types["GoF2Remake.Data.VrFlags"].Enabled=true end},
        {"input halted",function(x) x.types["GoF2Remake.Flight.Navigation"].InputHalted=true end},
        {"closing menu frame",function(x) x.types["GoF2Remake.Flight.Navigation"].PressesBlocked=true end},
        {"disabled camera",function(x) x.chase.enabled=false end},
        {"inactive player",function(x) x.p.isActiveAndEnabled=false end},
        {"external pilot",function(x) x.p.useBuiltInInput=false end},
        {"script camera",function(x) x.chase.scriptCamera=true end},
        {"cockpit",function(x) x.chase.firstPerson=true end},
        {"turret or free look follow",function(x) x.chase.follow={} end},
        {"launch input lock",function(x) x.p.inputLocked=true end},
        {"external control",function(x) x.p.externalControl=true end},
        {"death tumble",function(x) x.p.modelTumbling=true end},
        {"cutscene",function(x) x.level.Cutscene=true end},
        {"leaving orbit",function(x) x.level.Leaving=true end},
        {"drive arrival",function(x) x.level.DriveArriving=true end},
        {"warp",function(x) x.level.WarpHolds=true end},
        {"in-orbit docking",function(x) x.level.DockedInOrbit=true end},
        {"external dock",function(x) x.level.ExternalDocked=true end},
        {"player dead",function(x) x.health.Dead=true end},
        {"target dead",function(x) x.health.Target.Alive=false end},
        {"docking animation",function(x) x.dock.Busy=true end},
        {"mining",function(x) x.mining.State="Mining" end},
        {"native free look",function(x) x.free.FreeLookActive=true end},
        {"native first person",function(x) x.free.FirstPersonActive=true end},
        {"modals or rebind",function(x) x.types["GoF2Remake.Flight.GameControls"].BlocksMenus=true end},
        {"chat typing",function(x) x.types["GoF2Remake.Multiplayer.NetChat"].Typing=true end},
        {"chat closed frame",function(x) x.types["GoF2Remake.Multiplayer.NetChat"].JustStopped=true end},
        {"action menu",function(x) x.nav.MenuOpen=true end},
        {"map pause",function(x) x.nav.Paused=true end},
        {"pause menu flag",function(x) x.nav.PauseMenuOpen=true end},
        {"pause window",function(x) x.pause.IsOpen=true end},
        {"photo mode",function(x) x.photo.Active=true end},
        {"pointer over HUD",function(x) x.pointer=true end},
        {"text field focus",function(x) x.text=true; x.hud.root.focusController.focusedElement={} end},
        {"wrong camera target",function(x) x.chase.target={id=99} end},
        {"missing main camera",function(x) x.level.MainCamera=nil end},
        {"missing live target",function(x) x.health.Target=nil end},
    }
    for _,guard in ipairs(guards) do
        local g=fixture(); guard[2](g)
        check(not g.adapter.allowed(g.chase),"guard: "..guard[1])
    end
    f=fixture(); f.hud=nil
    check(f.adapter.allowed(f.chase),"missing optional HUD is not a fabricated busy state")
    f=fixture(); f.level.Health=nil
    check(f.adapter.allowed(f.chase),"health may be obtained from the same player component")
    f=fixture(); f.level.Health=nil; f.health=nil
    check(not f.adapter.allowed(f.chase),"unknown mandatory health rejects input")
    f=fixture(); f.level=nil
    check(f.adapter.camera()==nil and not f.adapter.allowed(f.chase),"unknown level rejects input")
    f=fixture(); f.types["GoF2Remake.Flight.Navigation"]=nil
    check(not f.adapter.allowed(f.chase),"unknown required navigation guards fail closed")
    return count
end
return run
