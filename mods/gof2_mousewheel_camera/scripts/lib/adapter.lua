-- GoF2 Remake's local flight camera and mouse bridge (Lua 5.2 / MoonSharp).
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function vector(value)
    if value==nil then return nil end
    local ok,x,y,z=pcall(function() return value.x,value.y,value.z end)
    if not ok or not finite(x) or not finite(y) or not finite(z) then return nil end
    return {x=x,y=y,z=z}
end
function M.new(game)
    local A={game=game}
    local cameraOwner,cachedChase,hullModel,hullRoot,cachedHull
    function A.field(object,key,fallback)
        if object==nil then return fallback end
        local ok,value=pcall(function() return object[key] end)
        if ok and value~=nil then return value end
        ok,value=pcall(game.field,object,key)
        if ok and value~=nil then return value end
        return fallback
    end
    function A.call(object,method,...)
        if object==nil then return nil end
        local ok,value,out1,out2=pcall(game.call,object,method,...)
        if not ok then return nil end
        return value,out1,out2
    end
    local function same(a,b)
        if a==nil or b==nil then return false end
        if a==b then return true end
        local ai,bi=A.call(a,"GetInstanceID"),A.call(b,"GetInstanceID")
        return ai~=nil and bi~=nil and ai==bi
    end
    local function component(object,class)
        if object==nil then return nil end
        local ok,value=pcall(game.component,object,class)
        return ok and value or nil
    end
    local function level()
        local ok,value=pcall(game.space)
        return ok and value or nil
    end
    local function player()
        local ok,value=pcall(game.player)
        return ok and value or nil
    end
    local function cameraComponent(chase)
        return component(chase,"UnityEngine.Camera")
    end
    function A.frame() return A.field("UnityEngine.Time","frameCount",0) end
    function A.dt() return A.field("UnityEngine.Time","deltaTime",0) end
    function A.id(object) return A.call(object,"GetInstanceID") end
    function A.camera()
        local l=level()
        if l==nil then return nil end
        local camera=A.field(l,"MainCamera")
        if camera==nil then return nil end
        if same(camera,cameraOwner) and cachedChase~=nil then return cachedChase end
        cameraOwner=camera; cachedChase=component(camera,"GoF2Remake.Flight.ChaseCamera")
        return cachedChase
    end
    local function optionalUiBlocked(l)
        if A.field("GoF2Remake.Flight.GameControls","BlocksMenus",false)
            or A.field("GoF2Remake.Multiplayer.NetChat","Typing",false)
            or A.field("GoF2Remake.Multiplayer.NetChat","JustStopped",false) then return true end
        local nav=A.field(l,"Navigation")
        if A.field(nav,"MenuOpen",false) or A.field(nav,"Paused",false)
            or A.field(nav,"PauseMenuOpen",false) then return true end
        local ok,hud=pcall(game.findOne,"GoF2Remake.UI.FlightHud")
        if not ok or hud==nil then return false end
        local pause=A.field(hud,"pauseMenu")
        if A.field(pause,"IsOpen",false) or A.field(A.field(pause,"Photo"),"Active",false) then return true end
        if A.call(hud,"PointerOverHud")==true then return true end
        local root=A.field(hud,"root")
        local focused=A.field(A.field(root,"focusController"),"focusedElement")
        return focused~=nil and A.call("GoF2Remake.UI.TextFieldKeys","InTextField",focused)==true
    end
    function A.allowed(chase,returningFromLook)
        if chase==nil then return false end
        local ok,mode=pcall(game.multiplayer)
        if not ok or mode~="none" then return false end
        ok,mode=pcall(game.scene)
        if not ok or mode~="Space" then return false end
        local dt=A.dt()
        if not finite(dt) or dt<=0 or A.field("UnityEngine.Time","timeScale",0)<=0 then return false end
        if A.field("GoF2Remake.Data.VrFlags","Enabled",false) then return false end
        if A.field("GoF2Remake.Flight.Navigation","InputHalted",true)
            or A.field("GoF2Remake.Flight.Navigation","PressesBlocked",true) then return false end
        local l,p=level(),player()
        if l==nil or p==nil or not same(chase,A.camera()) or not same(A.field(chase,"target"),p) then return false end
        if not A.field(chase,"enabled",false) or not A.field(p,"isActiveAndEnabled",false)
            or not A.field(p,"useBuiltInInput",false) then return false end
        if A.field(chase,"scriptCamera",true) or A.field(chase,"firstPerson",true)
            or A.field(chase,"follow")~=nil then return false end
        if A.field(p,"inputLocked",true) or A.field(p,"externalControl",true)
            or A.field(p,"modelTumbling",false) then return false end
        if A.field(l,"Cutscene",false) or A.field(l,"Leaving",false)
            or A.field(l,"DriveArriving",false) or A.field(l,"WarpHolds",false)
            or A.field(l,"DockedInOrbit",false) or A.field(l,"ExternalDocked",false) then return false end
        local health=A.field(l,"Health") or component(p,"GoF2Remake.Flight.PlayerHealth")
        local target=A.field(health,"Target")
        if health==nil or target==nil or A.field(health,"Dead",true)
            or not A.field(target,"Alive",false) then return false end
        local docking=A.field(l,"Docking") or component(p,"GoF2Remake.Flight.ObjectDocking")
        if A.field(docking,"Busy",false) then return false end
        local mining=A.field(l,"Mining")
        local state=A.field(mining,"State")
        if state~=nil and state~=0 and tostring(state)~="Idle" then return false end
        local look=A.field(l,"FreeLook")
        if (not returningFromLook and A.field(look,"FreeLookActive",false))
            or A.field(look,"FirstPersonActive",false) then return false end
        return not optionalUiBlocked(l)
    end
    function A.inputShipAllowed(ship)
        local chase=A.camera()
        return chase~=nil and same(A.field(chase,"target"),ship) and A.allowed(chase)
    end
    function A.manualAllowed(chase)
        local ok,mode=pcall(game.multiplayer)
        if not ok or mode~="none" then return false end
        ok,mode=pcall(game.scene)
        return ok and mode=="Space" and chase~=nil and same(chase,A.camera())
            and same(A.field(chase,"target"),player())
    end
    function A.rawWheel()
        local mouse=A.field("UnityEngine.InputSystem.Mouse","current")
        if mouse==nil then return 0 end
        local steps=A.call("GoF2Remake.UI.MouseWheel","Steps",mouse)
        return finite(steps) and steps or 0
    end
    -- InputControl exposes a string indexer for child controls. MoonSharp can
    -- route object[name] to that indexer instead of a property, and the CLR
    -- KeyNotFoundException escapes Lua pcall. Only use reflected getter methods.
    function A.controlPressed(control,fresh)
        return A.call(control,fresh and "get_wasPressedThisFrame" or "get_isPressed")==true
    end
    local function keyboardShortcut(keyGetter)
        local keyboard=A.field("UnityEngine.InputSystem.Keyboard","current")
        if keyboard==nil then return false end
        return A.controlPressed(A.call(keyboard,keyGetter),true)
    end
    function A.resetClick() return keyboardShortcut("get_homeKey") end
    function A.statusRequested()
        local ok,scene=pcall(game.scene)
        if not ok or scene~="Space" then return false end
        if A.field("GoF2Remake.Multiplayer.NetChat","Typing",false)
            or A.field("GoF2Remake.UI.PadKeyboard","TextEntryOpen",false) then return false end
        local okHud,hud=pcall(game.findOne,"GoF2Remake.UI.FlightHud")
        if okHud and hud~=nil then
            local root=A.field(hud,"root")
            local focused=A.field(A.field(root,"focusController"),"focusedElement")
            if focused~=nil and A.call("GoF2Remake.UI.TextFieldKeys","InTextField",focused)==true then return false end
        end
        return keyboardShortcut("get_f8Key")
    end
    function A.blockReason(chase)
        local ok,mode=pcall(game.multiplayer)
        if not ok then return "游戏接口不可用" end
        if mode~="none" then return "仅单人模式启用" end
        if chase==nil then return "未找到本地追踪镜头" end
        if A.dt()<=0 or A.field("UnityEngine.Time","timeScale",0)<=0 then return "游戏暂停" end
        if A.field(chase,"firstPerson",false) then return "驾驶舱视角" end
        if A.field(chase,"scriptCamera",false) then return "剧情镜头" end
        if A.field(chase,"follow")~=nil then return "自由观察、炮塔或外部跟随视角" end
        if not A.field(chase,"enabled",false) then return "原生镜头未启用" end
        if A.field("GoF2Remake.Flight.Navigation","InputHalted",true)
            or A.field("GoF2Remake.Flight.Navigation","PressesBlocked",true) then return "菜单、对话或输入保护" end
        local p=player()
        if A.field(p,"inputLocked",false) or A.field(p,"externalControl",false) then return "出入港或外部控制" end
        if optionalUiBlocked(level()) then return "界面或文本框占用输入" end
        return "其他原生保护条件" 
    end
    function A.profile(chase)
        if chase==nil or A.field(chase,"target")==nil then return nil end
        local index=A.field("GoF2Remake.Data.Session","ShipIndex")
        if not finite(index) or index<0 then return nil end
        local database=A.field("GoF2Remake.Data.Database","Shared")
        local ship=database and A.call(database,"Ship",index)
        -- Newer builds may expose a content key. Current CustomShipData does not.
        local key=A.field(ship,"key")
        if type(key)=="string" and key~="" then return key end
        local name=A.field(ship,"name","")
        if type(name)~="string" then name="" end
        return tostring(index)..":"..name
    end
    function A.hull(chase)
        local target=A.field(chase,"target")
        local root=A.field(target,"transform")
        local model=A.field(target,"visualModel")
        if root==nil or model==nil then return nil end
        if same(model,hullModel) and same(root,hullRoot) and cachedHull~=nil then
            return {center=vector(cachedHull.center),half=vector(cachedHull.half)}
        end
        local bounds=A.call("GoF2Remake.World.PlayerHull","HullBounds",root,model)
        local center=vector(A.field(bounds,"center"))
        local half=vector(A.field(bounds,"extents"))
        if center==nil or half==nil or half.x<=0 or half.y<=0 or half.z<=0 then return nil end
        hullModel=model; hullRoot=root; cachedHull={center=center,half=half}
        return {center=vector(center),half=vector(half)}
    end
    function A.offset(chase) return vector(A.field(chase,"offset")) end
    function A.look(chase) return vector(A.field(chase,"lookOffset")) end
    function A.setOffset(chase,value)
        local v=vector(value)
        if chase==nil or v==nil then error("invalid chase camera offset") end
        local typeObject=game.type("UnityEngine.Vector3")
        local clr=typeObject.__new(v.x,v.y,v.z)
        game.setField(chase,"offset",clr)
    end
    function A.far(chase)
        local far=A.field(cameraComponent(chase),"farClipPlane")
        return finite(far) and far>0 and far or nil
    end
    function A.setFar(chase,value)
        local camera=cameraComponent(chase)
        if camera==nil or not finite(value) or value<=0 then error("invalid camera far plane") end
        game.setField(camera,"farClipPlane",value)
    end
    function A.distance(chase)
        local camera=vector(A.field(A.field(chase,"transform"),"position"))
        local ship=vector(A.field(A.field(A.field(chase,"target"),"transform"),"position"))
        if not camera or not ship then return nil end
        local x,y,z=camera.x-ship.x,camera.y-ship.y,camera.z-ship.z
        local distance=math.sqrt(x*x+y*y+z*z)
        return finite(distance) and distance or nil
    end
    function A.persist() game.saveConfig() end
    function A.log(text) pcall(game.log,"GoF2 Re 滚轮自由镜头",tostring(text)) end
    function A.notice(text) pcall(game.message,text) end
    function A.reset()
        cameraOwner=nil; cachedChase=nil; hullModel=nil; hullRoot=nil; cachedHull=nil
    end
    return A
end
return M
