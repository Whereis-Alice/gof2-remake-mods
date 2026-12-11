-- Keep all native camera placement. Temporarily supply a dolly distance only.
local M={}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function same(a,b)
    return a and b and math.abs(a.x-b.x)<1e-5 and math.abs(a.y-b.y)<1e-5 and math.abs(a.z-b.z)<1e-5
end
local function length(v) return math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z) end
function M.new(adapter,config,storage,zoom)
    zoom=zoom or require("lib.zoom")
    local A=adapter
    local C={adapter=A,config=config,storage=storage,ready=false,states={},inputContext=nil,
        time=0,pending=false,lastChange=0,generation=0,errors=0,lastScale=1,inside={}}
    if type(storage.profiles)~="table" then storage.profiles={} end
    local function identity(chase) return A.id and A.id(chase) or chase end
    function C.active(chase,returningFromLook)
        return C.ready and C.config.enabled~=false and A.allowed(chase,returningFromLook)
    end
    function C.flush()
        if not C.pending then return end
        local ok,err=pcall(A.persist)
        if ok then C.pending=false else A.log("镜头配置保存失败："..tostring(err)) end
    end
    local function restoreFar(chase,state)
        if not state or state.appliedFar==nil then return end
        local actual=A.far(chase)
        if finite(actual) and math.abs(actual-state.appliedFar)<0.01 then
            A.setFar(chase,state.baseFar)
        end
        state.appliedFar=nil
    end
    function C.resetScene()
        C.generation=C.generation+1
        for _,state in pairs(C.states) do pcall(restoreFar,state.chase,state) end
        C.flush(); C.states={}; C.inside={}; C.inputContext=nil
        if A.reset then A.reset() end
    end
    function C.fail(err)
        C.errors=C.errors+1; C.ready=false
        A.log("已恢复原生镜头："..tostring(err))
        C.resetScene()
    end
    local function stateFor(chase)
        local profile=A.profile(chase)
        if type(profile)~="string" then profile="default" end
        local key=identity(chase)
        local state=C.states[key]
        if not state or state.profile~=profile then
            if state then restoreFar(chase,state) end
            local saved=C.config.rememberShips and C.storage.profiles[profile] or nil
            if not finite(saved) or saved<=0 then saved=1 end
            saved=math.max(C.config.minScale,math.min(C.config.maxScale,saved))
            state={profile=profile,current=saved,goal=saved,baseFar=A.far(chase),chase=chase}
            C.states[key]=state
        end
        state.chase=chase
        return state
    end
    local function remember(state)
        if C.config.rememberShips then
            C.storage.profiles[state.profile]=state.goal
            C.pending=true; C.lastChange=C.time
        end
    end
    function C.setScale(scale)
        if not finite(scale) or scale<C.config.minScale or scale>C.config.maxScale then return false end
        local chase=A.camera()
        if not chase or (A.manualAllowed and not A.manualAllowed(chase)) then return false end
        local state=stateFor(chase)
        state.goal=scale; remember(state)
        return true
    end
    function C.resetScale()
        local chase=A.camera()
        if not chase or (A.manualAllowed and not A.manualAllowed(chase)) then return false end
        local state=stateFor(chase)
        state.goal=1; remember(state)
        return true
    end
    function C.withInput(original,ship)
        local previous=C.inputContext
        C.inputContext=ship
        local result=table.pack(pcall(original,ship))
        C.inputContext=previous
        if not result[1] then error(result[2]) end
        return table.unpack(result,2,result.n)
    end
    function C.wheel(original,mouse)
        local steps=original(mouse)
        if C.ready and C.config.enabled~=false and C.inputContext~=nil
            and A.inputShipAllowed(C.inputContext) then return 0 end
        return steps
    end
    local function farther(chase,state,offset,hull)
        local actual=A.far(chase)
        if not finite(actual) or actual<=0 then return end
        if state.appliedFar==nil or math.abs(actual-state.appliedFar)>0.01 then state.baseFar=actual end
        local reach=hull and hull.half and length(hull.half) or 0
        local distance=A.distance and A.distance(chase) or nil
        if not finite(distance) then distance=length(offset) end
        distance=math.max(distance,length(offset))
        local base=A.offset(chase)
        local extra=base and math.max(0,distance-length(base)) or 0
        local needed=math.min(1000000,math.max(distance+reach*2+1000,state.baseFar+extra))
        local far=math.max(state.baseFar,needed)
        if math.abs(far-actual)>0.01 then A.setFar(chase,far) end
        -- Unity stores float32; ownership must use its actual read-back value.
        state.appliedFar=A.far(chase)
    end
    function C.wrap(original,chase,advance)
        local key=identity(chase)
        C.lastCallbackFrame=A.frame()
        if C.inside[key] then return original(chase) end
        local returningFromLook=advance==false
        if not C.active(chase,returningFromLook) then
            pcall(restoreFar,chase,C.states[key])
            return original(chase)
        end
        local base,look=A.offset(chase),A.look(chase)
        if not base or not look then return original(chase) end
        local state=stateFor(chase)
        local hull=A.hull(chase)
        local minimum=zoom.minimumScale(base,look,hull,C.config)
        state.goal=math.max(minimum,math.min(C.config.maxScale,state.goal))
        if advance and state.frame~=A.frame() then
            state.frame=A.frame()
            local dt=A.dt()
            if finite(dt) and dt>0 then
                C.time=C.time+math.min(dt,0.25)
                local steps=A.rawWheel()
                local resetEnabled=C.config.resetOnShortcut
                if resetEnabled==nil then resetEnabled=C.config.resetOnMiddleClick end
                local reset=resetEnabled and A.resetClick()
                C.lastWheel=steps
                if reset then state.goal=math.max(minimum,1); remember(state)
                elseif finite(steps) and steps~=0 then
                    state.goal=math.max(minimum,zoom.step(state.goal,steps,C.config)); remember(state)
                end
                state.current=zoom.smooth(state.current,state.goal,dt,C.config)
                if C.pending and C.time-C.lastChange>=0.35 then C.flush() end
            end
        end
        state.current=math.max(minimum,state.current)
        local offset,why=zoom.offset(base,look,state.current)
        if not offset or why then return original(chase) end
        C.lastScale=state.current
        local generation=C.generation
        local applied,err=pcall(A.setOffset,chase,offset)
        if not applied then
            pcall(A.setOffset,chase,base)
            C.fail(err); return original(chase)
        end
        -- Large mod ships expose float32 rounding far above an absolute epsilon.
        local appliedActual=A.offset(chase)
        C.inside[key]=true
        local result=table.pack(pcall(original,chase))
        C.inside[key]=nil
        -- Native/mod writes performed inside the original are retained.
        if same(A.offset(chase),appliedActual) then
            local ok,restoreError=pcall(A.setOffset,chase,base)
            if not ok then C.fail(restoreError) end
        end
        if not result[1] then pcall(restoreFar,chase,state); error(result[2]) end
        C.lastCameraFrame=A.frame()
        if C.generation==generation and C.active(chase,returningFromLook) then
            local ok,farError=pcall(farther,chase,state,offset,hull)
            if not ok then C.fail(farError) end
        else pcall(restoreFar,chase,state) end
        return table.unpack(result,2,result.n)
    end
    return C
end
return M
