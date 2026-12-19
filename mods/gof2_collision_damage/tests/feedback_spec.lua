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
        f.particles={};f.sounds={};f.destroyed={};f.loads=0;f.placed=0
        f.ship.transform.rotation={w=1}
        function f.game.addComponent(owner,class)
            check(owner==f.ship and class=="UnityEngine.AudioSource","dedicated source only on this ship")
            f.source={};return f.source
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
            elseif o==f.source and m=="Play" then f.started=true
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
    local wide=fixture()
    wide.hull={center=v(2,0,0),half=v(20,3,8),scale=v(1,1,1)}
    wide.impact(armor)
    check(wide.particles[1].point.x==22,"contact follows the near surface of an offset hull")
    wide.fx.impact(wide.npc,shield,wide.player,nil,120,v(-1))
    check(wide.particles[2].point.x==-18,"opposite surface accounts for the same centre offset")
    f.impact({total=0,hull=100},nil);f.impact(true,false);f.impact(nil,{total=-1,armor=800})
    check(#f.sounds==4 and #f.particles==4,"missing, inconsistent and zero losses are silent")
    f.fx.reset();f.impact(shield)
    check(f.loads==2,"database reset releases cached effect bank")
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
    return checks
end
