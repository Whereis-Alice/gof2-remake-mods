-- Shared CLR-shaped device, flight and collision fixture.
return function(Equipment,check)
    local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
    local function fixture(tier)
        tier=tier or 1
        local f={fields=0,calls={},nativeOriginal=0,messages={},warnings={},priority=0,clears=0,hookOff=0,timeScale=1}
        f.combatAudio={boosters={{id=71},{id=72},{id=73},{id=74},{id=195}}}
        local function transform(p)
            local t={position=p or v(),forward=v(1),lossyScale=v(1,1,1)}
            function t:TransformPoint(x) return v(self.position.x+x.x,self.position.y+x.y,self.position.z+x.z) end
            function t:InverseTransformDirection(x) return x end
            return t
        end
        f.model={TopSpeed=2,Throttle=0.4,FreeFlight=true,FreeVelocity=v(2),CruiseVisual=0,TurnScale=0.15}
        function f.model:UpdateCruise(on,ms) self.CruiseVisual=on and 1 or 0 end
        f.ship={id=1,Model=f.model,transform=transform(),metersPerUnit=0.05,SpeedMetersPerSecond=100,
            DriveMs=0,steeringLocked=false}
        function f.ship:SetThrottle(n) self.Model.Throttle=n end
        f.player={id=1,kind="player",object=f.ship,transform=f.ship.transform,collision={probe={radius=3}},allowed=true}
        f.target={id=2,Alive=true,isShip=true,hostileToPlayer=true,isActiveAndEnabled=true,radius=10,transform=transform(v(600))}
        f.npc={id=20,object={id=20},target=f.target,transform=f.target.transform,allowed=true,velocity=v()}
        f.target.npc=f.npc
        f.rules={Active=true,available=true,cancelled=0}
        function f.rules:Cancel() self.cancelled=self.cancelled+1;self.Active=false;self.cooldown=true; return true end
        f.entry={item={index=500+tier},rules=f.rules}
        local mounted={f.entry}
        f.devices={id=30,weapons={LockTarget=f.target},Devices=mounted,devices=mounted}
        local A={}
        function A.field(o,k,default)
            f.fields=f.fields+1
            if type(o)=="string" then
                if k=="InputHalted" then return f.halted or false end
                if k=="Cruising" then return f.cruising or false end
                if k=="PlayerFactor" then return f.factor or 1 end
                if k=="timeScale" then return f.timeScale end
                return default
            end
            if type(o)=="table" and k=="Count" then return #o end
            local value=type(o)=="table" and o[k] or nil
            return value==nil and default or value
        end
        function A.id(o) return o and o.id or tostring(o) end
        function A.player() return f.player end
        function A.dt() return f.dt or 1/60 end
        function A.playerAllowed(p) return p and p.allowed end
        function A.component(target,name)
            if target==f.ship and name=="GoF2Remake.Flight.PlayerDevices" then return f.devices end
            return target.npc and target.npc.object
        end
        function A.npc(object) return object==f.npc.object and f.npc or nil end
        function A.npcAllowed(a) return a and a.allowed end
        function A.nativeNpcVelocity(a) return a.velocity end
        function A.nativeHull() return f.hull end
        function A.position(a) return a.transform and a.transform.position end
        function A.notice(t) f.messages[#f.messages+1]=t end
        function A.warn(_,t) f.warnings[#f.warnings+1]=t end
        function A.log(t) f.messages[#f.messages+1]=t end
        local R={ready=true,config={enabled=true}}
        function R.active() return f.active~=false end
        function R.priority(t,ttl) f.priority=f.priority+1;f.priorityTarget=t;f.priorityTTL=ttl;return f.accepted~=false end
        function R.priorityReady() return f.ready~=false end
        function R.clearPriority(t) f.clears=f.clears+1;f.cleared=t end
        function R.onHit(fn) f.listener=fn; return function() f.listener=nil end end
        local game={}
        function game.type() return {__new=v} end
        function game.item(key)
            local id=tonumber(key:match("inertial_ram_(%d)$"))
            return id and 500+id or -1
        end
        function game.get(list,i) return list and list[i+1] end
        function game.setField(o,k,value)
            if f.setError==k then error("field failure") end
            o[k]=value
        end
        function game.call(o,m,...)
            f.calls[m]=(f.calls[m] or 0)+1
            if f.callError==m then error("call failure") end
            if o==f.devices and m=="Use" then return f.e.use(f.original,o,...) end
            if type(o)=="table" and m=="RemoveAt" then table.remove(o,select(1,...)+1); return end
            if type(o)=="table" and m=="Insert" then
                local index,value=...
                table.insert(o,index+1,value)
                return
            end
            if o=="GoF2Remake.Flight.WeaponFx" and m=="Load" then return not f.fxMissing and {Shot={clip=true}} or nil end
            if o=="GoF2Remake.Flight.CombatAudio" and m=="Load" then return f.combatAudio end
            local method=type(o)=="table" and o[m]
            if method then return method(o,...) end
            return nil
        end
        function game.hook(o,k,fn)
            if f.hookError then error("hook failure") end
            local h={object=o,key=k,old=o[k],written=function() return fn(nil) end}
            o[k]=h.written
            return h
        end
        function game.off(h)
            f.hookOff=f.hookOff+1
            if h.object[h.key]==h.written then h.object[h.key]=h.old end
        end
        A.call=game.call
        f.game,f.A,f.R=game,A,R
        f.e=Equipment.new(game,A,R)
        function f.original() f.nativeOriginal=f.nativeOriginal+1;return "native" end
        function f.begin()
            check(f.e.canFire(f.original,f.devices,f.entry),"valid mounted device can fire")
            f.e.fire(f.original,f.devices,f.entry)
        end
        function f.step(dt)
            f.e.tick(dt or 0.1)
            -- ModScriptDriver and the ship both tick once. Observe the guide
            -- that the native ShipController would actually invoke this frame.
            if f.ship.autopilotTarget and not f.skipNativeGuide then f.ship.autopilotTarget() end
        end
        function f.charge() for i=1,31 do f.step(1/60) end end
        function f.chargeAt(dt)
            for i=1,math.ceil(0.5/dt) do f.step(dt) end
        end
        return f
    end
    return fixture,v
end
