-- Exercise the real event handlers across delayed and rebuilt flight HUDs.
return function(diagnostics, mainSource)
    local checks = 0
    local function check(value, message) checks=checks+1; assert(value, message) end
    local handlers, labels, panels, styles = {}, {}, {}, {}
    local mode, hud, failStyle = "Space", nil, false
    local function root()
        return {Add=function(self, element) element.parent=self end}
    end
    local function visual()
        local element = {children={}}
        function element:Add(child)
            self.children[#self.children+1]=child
            child.parent=self
        end
        function element:RemoveFromHierarchy() self.parent=nil end
        panels[#panels+1]=element
        return element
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
        local element = {text=text}
        function element:RemoveFromHierarchy() self.parent=nil end
        labels[#labels+1] = element
        return element
    end}
    local VisualElement = {__new=visual}
    local oldGame,oldLabel,oldVisual = _G.game,_G.Label,_G.VisualElement
    _G.game,_G.Label,_G.VisualElement = game,Label,VisualElement
    local loaded,err = pcall(assert(load(mainSource,"@scripts/main.lua")))
    _G.game,_G.Label,_G.VisualElement = oldGame,oldLabel,oldVisual
    -- Callbacks refer to these globals at runtime too, just like MoonSharp.
    check(loaded,"display main initializes: "..tostring(err))
    _G.game,_G.Label,_G.VisualElement = game,Label,VisualElement

    local values = {100,1,1,1000,1000,50,50,10,500,1.5,10,0.5,2,
        632.45553203368,632.45553203368,632.45553203368,632.45553203368,false,
        632,0,0,400,200,32,
        600,700,200,300,600,700,150,
        500,600,250,350,600,650,50}
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    check(#labels==0 and #panels==0,"an event before HUD creation waits without losing the result")
    hud={root=root()}
    handlers.update(0.25)
    check(#labels==3 and #panels==1 and panels[1].parent==hud.root,"pending panel attaches when the HUD becomes ready")
    local summary,config,details,element=labels[1],labels[2],labels[3],panels[1]
    check(summary.text=="本次最终伤害（实损）：玩家 632 / 敌舰 632",
        "per-side final damage leads the panel")
    check(element.children[1]==summary and element.children[2]==config and element.children[3]==details,
        "both configurations sit immediately below damage and above all formulas")
    check(config.text:find("玩家撞前：护盾 600/700",1,true)~=nil
        and config.text:find("速度 150.0 m/s",1,true)~=nil,
        "configuration label shows captured health pools and flight speed")
    check(details.text:find("基础伤害 B",1,true)~=nil,
        "the full formula sits below the easy-to-read totals")
    check(details.text:find("玩家 700 + 300 = 1000",1,true) and details.text:find("公式复核  通过",1,true),
        "consistent pre-impact maxima are checked on the mounted HUD")
    check(styles[details].whiteSpace=="normal" and styles[element].maxWidth=="90%",
        "long formulas wrap within the viewport")
    check(element.pickingMode==1 and summary.pickingMode==1 and config.pickingMode==1 and details.pickingMode==1,
        "read-only diagnostic panel does not capture flight pointer input")
    check(styles[element].right==24 and styles[element].bottom==24,
        "the panel sits at the lower-right corner")
    check(styles[element].backgroundColor=="#17212B99",
        "the lower-right panel background has alpha transparency")

    local previous=hud.root
    hud.root=root()
    handlers.update(0.25)
    check(element.parent==hud.root and element.parent~=previous,
        "a root rebuilt during the nine-second display gets the same panel reattached")
    check(#panels==1 and #labels==3,"HUD rebuild reuses its panel and labels")
    element.parent=nil
    handlers.update(0.25)
    check(element.parent==hud.root,"an element removed from the same root is reattached")

    hud.root=root();failStyle=true
    handlers.update(0.25)
    failStyle=false;handlers.update(0.25)
    check(element.parent==hud.root and styles[element]~=nil,
        "failed style setup is retried after a HUD rebuild")

    values[30]=820
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    check(#panels==1 and details.text:find("未通过",1,true) and details.text:find("实际代入 1000",1,true),
        "a later inconsistent hit replaces a previous pass in the same panel")
    values[30]=700
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    check(details.text:find("公式复核  通过",1,true) and not details.text:find("实际代入",1,true),
        "the next matching event clears the previous warning")
    handlers.update(0)
    check(element.parent==hud.root,"pausing freezes the result timeout")
    handlers.update(10)
    check(element.parent==nil,"expired result is removed from the HUD")
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    local latest=panels[#panels]
    mode="Station"; handlers.scene(mode)
    check(latest.parent==nil,"leaving flight removes the label")
    mode="Space"; handlers.scene(mode)
    check(#panels==2,"re-entering flight does not resurrect an old result")
    handlers["gof2_collision_damage:manual_hit_v1"](table.unpack(values))
    latest=panels[#panels]
    handlers.stop()
    check(latest.parent==nil,"stopping the mod removes its HUD element")
    _G.game,_G.Label,_G.VisualElement=oldGame,oldLabel,oldVisual
    return checks
end
