-- Exercise the production equipment -> feedback path against tiny CLR fixtures.
return function(Feedback)
    local checks=0
    local function check(ok,msg) checks=checks+1; assert(ok,msg) end
    local fresh,v=require("tests.equipment_fixture")(require("lib.ram_equipment"),check)
    local function fixture(tier)
        local f=fresh(tier)
        local native=f.game.call
        local look={spec={}}
        for _,slot in ipairs({"start","vanish","appear","loop","absorb","fury","hit","end"}) do
            look.spec[slot]={kind=slot}
            look[slot]={{sound=slot}}
        end
        f.particles={};f.sounds={};f.destroyed={};f.loads=0;f.placed=0;f.sources={}
        local field=f.A.field
        f.A.field=function(o,k,v0)
            if k=="SfxVolume" then return f.volume or 1 end
            if k=="isActiveAndEnabled" and f.inactiveSpeaker and o==f.sources[1] then return false end
            if f.inaccessible and o==look and (k=="absorb" or k=="hit" or k=="fury") then return "unreadable" end
            return field(o,k,v0)
        end
        f.ship.transform.rotation={w=1}
        function f.game.addComponent(owner,class)
            check(owner==f.ship and class=="UnityEngine.AudioSource","dedicated source only on this ship")
            local src={}
            f.sources[#f.sources+1]=src
            return src
        end
        function f.game.call(o,m,...)
            local a,b,c,d,e,g=...
            if o=="GoF2Remake.Flight.WeaponFx" and m=="Load" then
                f.loads=f.loads+1
                check(a==501,"all tiers and manual impacts share the first item's preloaded bank")
                if f.missing then return {} end
                return {rite=look}
            elseif o==look then
                if f.particleError then error("particles unavailable") end
                local particle={kind=a.kind,point=b,rotation=c,velocity=d,follow=e,scale=g}
                f.particles[#f.particles+1]=particle
                return particle
            elseif o=="GoF2Remake.Flight.Sfx" and m=="PlayAt" then
                if f.soundError then error("Sfx unavailable") end
                f.sounds[#f.sounds+1]={sound=a.sound,point=b,volume=c}
            elseif o=="UnityEngine.Object" and m=="Destroy" then
                f.destroyed[a]=(f.destroyed[a] or 0)+1
            elseif m=="PlayOneShot" then
                if f.soundError or f.localError then error("speaker unavailable") end
                f.sounds[#f.sounds+1]={sound=a.sound,source=o,volume=b}
            elseif m=="Play" and o.loop then f.source=o;f.started=true
            elseif o==f.source and m=="Stop" then f.stopped=true
            elseif m=="Place" then
                f.placed=f.placed+1
                if f.loopError then error("place unavailable") end
            else return native(o,m,...) end
        end
        f.R.feedback=Feedback.new(f.game,f.A,f.R)
        f.fx=f.R.feedback
        function f.impact(report,playerReport,speed)
            return f.fx.impact(f.npc,report,f.player,playerReport,speed or 200,v(1))
        end
        return f
    end
    for tier=1,3 do
        local f=fixture(tier);f.begin()
        check(f.loads==1 and #f.sounds==1 and f.sounds[1].sound=="vanish","one charge cue")
        check(f.particles[1].kind=="start" and f.particles[1].follow==f.player.transform,"charge follows manual flight")
        f.charge()
        check(f.destroyed[f.particles[1]]==1 and f.particles[2].kind=="appear","charge stops before ignition")
        check(f.particles[3].kind=="loop" and f.particles[3].follow==f.player.transform,"jets follow the ship")
        check(f.started and f.source.loop and f.source.clip.sound=="loop" and f.placed==1,"engine starts in the native sound mix")
        check(f.sounds[2].sound=="appear" and not f.calls.Play,"no extra native device shot")
        local elapsed=f.e.state.elapsed
        f.step(0);f.step(0);f.step(0)
        check(f.e.state.elapsed==elapsed and f.calls.Pause==1 and not f.stopped,"pause silences the owned engine only once")
        for i=1,60 do f.step(1/60) end
        check(f.calls.UnPause==1,"resume restarts the same source only once")
        check(f.placed<=11 and #f.particles==3 and f.loads==1,"no per-frame particle creation or bank loading")
        f.e.use(f.original,f.devices,0,false)
        check(f.stopped and f.destroyed[f.source]==1 and f.destroyed[f.particles[3]]==1,"release destroys only the owned loop and jets")
        check(f.particles[4].kind=="end" and f.sounds[3].sound=="end","manual release vents once")
        f.e.reset()
        check(f.destroyed[f.source]==1 and f.destroyed[f.particles[3]]==1,"reset cannot release twice")
    end
    local f=fixture()
    local shield={shield=30,armor=0,hull=0,total=30}
    local armor={shield=5,armor=92,hull=0,total=97}
    local hull={shield=5,armor=15,hull=200,total=220}
    for i,case in ipairs({{shield,hull,"absorb"},{armor,shield,"fury"},{hull,armor,"hit"},{false,armor,"fury"}}) do
        check(f.impact(case[1],case[2]),"native effect bank was used")
        check(f.particles[i].kind==case[3] and f.sounds[i].sound==case[3],"layer follows verified pool loss")
        check(f.particles[i].point.x==10 and not f.particles[i].follow,"contact effect stays on corrected surface")
    end
    check(f.particles[1].scale<f.particles[3].scale and f.sounds[1].volume<f.sounds[3].volume,"intensity reflects measured losses")
    check(#f.sources==1 and f.sounds[4].source==f.sources[1],"repeated impacts reuse one source per pilot")
    check(f.sources[1].priority==16 and f.sources[1].spatialBlend==0 and f.sources[1].loop==false,"high priority cockpit channel needs no camera attenuation")
    local wide=fixture()
    wide.hull={center=v(2,0,0),half=v(20,3,8),scale=v(1,1,1)}
    wide.impact(armor)
    check(wide.particles[1].point.x==22,"contact follows the near surface of an offset hull")
    wide.fx.impact(wide.npc,shield,wide.player,nil,120,v(-1))
    check(wide.particles[2].point.x==-18,"opposite surface accounts for the same centre offset")
    f.impact({total=0,hull=100},nil);f.impact(true,false);f.impact(nil,{total=-1,armor=800})
    check(#f.sounds==4 and #f.particles==4,"missing, inconsistent and zero losses are silent")
    f.fx.reset();f.impact(shield)
    check(f.loads==2 and f.destroyed[f.sources[1]]==1,"database reset releases cached effect bank and owned source")
    f=fixture();f.begin();f.charge();f.impact(hull);f.listener(f.target,300,20,90,2,shield,hull)
    local speaker=f.sounds[3].source
    check(f.stopped and #f.sounds==3 and speaker and speaker~=f.source,"impact plays on its own voice before drive shutdown")
    check(not f.destroyed[speaker] and f.destroyed[f.source]==1,"drive shutdown never cuts off the impact")
    f.fx.reset();check(f.destroyed[speaker]==1,"level exit releases cockpit voice")
    f=fixture();f.volume=.25;f.impact(hull,shield,600)
    check(math.abs(f.sounds[1].volume-.25)<1e-5,"cockpit one-shot applies the game volume exactly once")
    f.volume=0;f.impact(hull)
    check(#f.sounds==1 and #f.particles==2,"the game mute setting preserves visuals")
    f=fixture();f.localError=true;f.impact(hull)
    check(#f.sounds==1 and f.sounds[1].point and not f.sounds[1].source,"failed dedicated speaker falls back to the pool once")
    f=fixture();f.inactiveSpeaker=true;f.impact(hull)
    check(#f.sounds==1 and f.sounds[1].point and f.destroyed[f.sources[1]]==1,"disabled source cannot silently consume the hit")
    f=fixture();f.inaccessible=true
    f.game.get=function() error("array inaccessible") end
    local requests=0
    f.game.sound=function(path,fn) requests=requests+1;fn({sound=path}) end
    f.fx.preload();f.fx.preload()
    check(requests==3 and f.impact(hull) and f.sounds[1].sound=="fx/hull.ogg","an inaccessible CLR array uses the loose clip, loaded once")
    check(#f.particles==1 and f.particles[1].kind=="hit","loose audio leaves the particle bank intact")
    f=fixture();f.missing=true
    local pending={}
    f.game.sound=function(path,fn) pending[path]=fn end
    f.fx.preload()
    check(pending["fx/armor.ogg"] and pending["fx/hull.ogg"] and pending["fx/shield.ogg"],"bank failure requests all three attack clips")
    pending["fx/hull.ogg"]({sound="alternate"})
    check(f.impact(hull) and f.sounds[1].sound=="alternate" and not f.particles[1],"audio can play from a loose clip even without the bank")
    f.fx.reset();pending["fx/shield.ogg"]({sound="stale"})
    check(not f.impact(shield) and #f.sounds==1,"old preload callbacks cannot leak into the next flight")
    f=fixture();f.begin();f.charge();f.listener(f.target,300,20,90,2,shield,armor)
    check(f.stopped and #f.sounds==2 and #f.particles==3,"impact does not also emit a cancellation vent")
    f=fixture();f.begin();f.e.reset()
    check(f.destroyed[f.particles[1]]==1 and not f.source and #f.sounds==1,"reset during calibration releases coil without launch")
    f=fixture();f.begin();f.charge();f.devices.weapons.LockTarget=nil;f.step()
    check(f.stopped and f.destroyed[f.source]==1 and f.ship.DriveMs==0,"loss of lock cleans up engine and flight")
    f=fixture();f.R.config.soundVolume=0;f.R.config.effectScale=0;f.begin();f.charge();f.impact(hull);f.e.reset()
    check(f.loads==0 and #f.particles==0 and #f.sounds==0 and not f.calls.Play and not f.source,"disabled effects use no bank or stock fallback")
    f=fixture();f.R.config.soundVolume=0;f.begin();f.charge();f.impact(shield)
    check(#f.particles==4 and #f.sounds==0 and not f.calls.Play and not f.source,"audio off leaves visuals")
    f=fixture();f.R.config.effectScale=0;f.begin();f.charge();f.impact(armor)
    check(#f.particles==0 and #f.sounds==3 and f.started,"visuals off leaves audio")
    f=fixture();f.missing=true;f.begin();f.missing=false;f.charge()
    check(f.loads==2 and f.calls.Play==1 and f.started,"late asynchronous load retries at ignition after one stock fallback")
    f=fixture();f.particleError=true;f.soundError=true;f.loopError=true;f.begin();f.charge()
    check(f.ship.DriveMs==360 and f.e.state.phase=="dashing" and f.stopped,"failed presentation cannot interrupt steering")
    check(not f.impact(hull),"failed custom sound allows stock impact fallback")
    f.e.reset()
    check(f.ship.DriveMs==0 and f.destroyed[f.source]==1,"failed engine positioning self-cleans only once")
    -- Use the real runtime, controller, velocity fallback and sound code
    -- together. Simulate only the C# contact, native clocks and HP receiver.
    -- MoonSharp 3 corrupts a generic for iterator when a named table
    -- method is declared inside it. Build each fixture in its own scope.
    local function simulate(tier,free)
        local f=fixture(tier)
        local A=f.A
        f.model.FreeFlight=free
        f.ship.transform.right=v(0,1)
        f.player.collision.id=1
        f.npc.targetId=2
        local frame=900
        local received,ui,restores,handlers={},{},0,{}
        function A.frame() return frame end
        function A.active() return true end
        function A.nativePriority() return true end
        function A.nativePriorityReady() return true end
        function A.nativeClearPriority() f.clears=f.clears+1 end
        function A.nativePrepare() return {} end
        function A.nativeRestore() restores=restores+1 end
        function A.nativeRamContact() return f.npc,1 end
        function A.nativeMass() return 1 end
        function A.baseHull() return 400 end
        function A.baseArmor() return 100 end
        function A.emit(name) ui[#ui+1]=name end
        function A.damage(actor,request)
            received[#received+1]={actor=actor,request=request,previousSounds=#f.sounds}
            if actor==f.player then return shield end
            return ({shield,armor,hull})[tier]
        end
        local oldOff=f.game.off
        function f.game.patch(_,name,fn) handlers[name]=fn;return name end
        function f.game.off(h)
            if type(h)=="string" then handlers[h]=nil;return true end
            return oldOff(h)
        end
        local bridge=require("lib.native").attach(require("lib.adapter").new(f.game),f.game)
        A.nativePlayerVelocity=bridge.nativePlayerVelocity
        local conf={enabled=true,massOverrides={},maxNativeTests=16,minMass=.5,maxMass=4,teleportSpeedMps=3000,
            graceSeconds=.5,minSpeed=10,releaseSeconds=.12,damageMultiplier=1,ramDamageMultiplier=2}
        local runtime=require("lib.runtime").new(A,conf)
        runtime.ready=true
        runtime.feedback=Feedback.new(f.game,A,runtime)
        f.e=require("lib.ram_equipment").new(f.game,A,runtime)
        runtime.setGuidedContactClassifier(f.e.isGuidedTarget)
        f.begin();f.charge()
        local speed=f.ship.DriveMs
        check(speed==({360,450,540})[tier],"native drive after calibration")
        f.ship.SpeedMetersPerSecond=speed
        f.model.FreeVelocity=v(speed/50)
        local function contact()
            runtime.nativeUpdate(function(c)
                runtime.checkHulls(function(self)
                    runtime.ram(function() error("bilateral hit fell back to vanilla") end,self,v(-1))
                end,c,false)
            end,f.player.collision)
            runtime.tick(1/60)
            frame=frame+1
        end
        contact();contact()
        check(#received==2 and received[1].actor==f.npc and received[2].actor==f.player,"one bilateral settlement on sustained contact")
        local expected=({216,301.869176962472,396.817338330875})[tier]
        check(math.abs(received[1].request-expected)<1e-7 and math.abs(received[2].request-expected)<1e-7,
            "each tier uses the actual flight vector and the same new curve on both ships")
        check(received[1].previousSounds==2 and received[2].previousSounds==2,"no extra effects before either damage call")
        local cue=f.sounds[3]
        check(#f.sounds==3 and cue and cue.sound==({"absorb","fury","hit"})[tier],"the real collision reaches one material voice")
        check(cue.source~=f.source and not f.destroyed[cue.source] and f.stopped,"engine stops while the impact plays")
        check(f.rules.cancelled==1 and f.rules.cooldown and f.clears==1 and restores==2,"cooldown, priority and both collision scopes restored")
        check(f.e.statistics.hits==1 and #ui==0 and #f.warnings==0,"one hit, no manual overlay or warnings")
        if free then
            check(math.abs(f.model.FreeVelocity.x+math.min(44,speed*.09)/50)<1e-6 and not next(handlers),"measured mass response feeds free flight")
        else
            check(f.e.status().phase=="recovery" and handlers.StepMoveSpeed and handlers.StepStrafe,"classic response after the exact same strike")
        end
        f.e.reset();runtime.reset(true)
        check(not next(handlers) and f.destroyed[cue.source]==1,"scene cleanup removes movement and audio")
    end
    for tier=1,3 do
        simulate(tier,false)
        simulate(tier,true)
    end
    return checks
end
