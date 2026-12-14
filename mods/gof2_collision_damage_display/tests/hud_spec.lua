-- Exercise the real event handlers across delayed and rebuilt flight HUDs.
return function(diagnostics, mainSource)
    local checks = 0
    local function check(value, message) checks=checks+1; assert(value, message) end
    local handlers, labels, styles = {}, {}, {}
    local mode, hud, failStyle = "Space", nil, false
    local function root()
        return {Add=function(self, element) element.parent=self end}
    end
    local game = {}
    function game.on(name, fn) handlers[name]=fn end
    function game.scene() return mode end
    function game.findOne() return hud end
    function game.field(object,name)
        if object=="UnityEngine.UIElements.PickingMode" and name=="Ignore" then return 1 end
        return object[name]
    end
    function game.call(object,name,...) return object[name](object,...) end
    function game.style(element, style)
        if failStyle then error("temporary style failure") end
        styles[element]=style
    end
    function game.log() end
    local Label = {__new=function(text)
        local element = {text=text, RemoveFromHierarchy=function(self) self.parent=nil end}
        labels[#labels+1] = element
        return element
    end}
    local oldGame,oldLabel = _G.game,_G.Label
    _G.game,_G.Label = game,Label
    local loaded,err = pcall(assert(load(mainSource,"@scripts/main.lua")))
    _G.game,_G.Label = oldGame,oldLabel
    -- Callbacks refer to these globals at runtime too, just like MoonSharp.
    check(loaded,"display main initializes: "..tostring(err))
    _G.game,_G.Label = game,Label

    local values = {100,1,1,1000,1000,50,50,10,500,1.5,10,0.5,2,
        632.45553203368,632.45553203368,632.45553203368,632.45553203368,false,
        632,0,0,400,200,32}
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    check(#labels==0,"an event before HUD creation waits without losing the result")
    hud={root=root()}
    handlers.update(0.25)
    check(#labels==1 and labels[1].parent==hud.root,"pending result attaches when the HUD becomes ready")
    local element=labels[1]
    check(element.text:find("基础伤害 B",1,true)~=nil,
        "HUD receives the actual formatted formula")
    check(styles[element].whiteSpace=="normal" and styles[element].maxWidth=="90%",
        "long formulas wrap within the viewport")
    check(element.pickingMode==1,"read-only diagnostic label does not capture flight pointer input")

    local previous=hud.root
    hud.root=root()
    handlers.update(0.25)
    check(element.parent==hud.root and element.parent~=previous,
        "a root rebuilt during the nine-second display gets the same label reattached")
    check(#labels==1,"HUD rebuild reuses the existing label")
    element.parent=nil
    handlers.update(0.25)
    check(element.parent==hud.root,"an element removed from the same root is reattached")

    hud.root=root();failStyle=true
    handlers.update(0.25)
    failStyle=false;handlers.update(0.25)
    check(element.parent==hud.root and styles[element]~=nil,
        "failed style setup is retried after a HUD rebuild")

    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    check(#labels==1,"another impact replaces the result without duplicate labels")
    handlers.update(0)
    check(element.parent==hud.root,"pausing freezes the result timeout")
    handlers.update(10)
    check(element.parent==nil,"expired result is removed from the HUD")
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    local latest=labels[#labels]
    mode="Station"; handlers.scene(mode)
    check(latest.parent==nil,"leaving flight removes the label")
    mode="Space"; handlers.scene(mode)
    check(#labels==2,"re-entering flight does not resurrect an old result")
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    latest=labels[#labels]
    handlers.stop()
    check(latest.parent==nil,"stopping the mod removes its HUD element")
    _G.game,_G.Label=oldGame,oldLabel
    return checks
end
