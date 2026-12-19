-- Presentation only. WeaponFx is used as a loader for this mod's particle
-- descriptions and clips. No stock Rite ability, weapon or damage is fired.
local M={}
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
local function positive(n) return type(n)=="number" and n>0 and n<math.huge end
local function amount(r) return type(r)=="table" and positive(r.total) and r.total or 0 end
local function layer(r)
    if amount(r)==0 then return nil end
    if positive(r.hull) then return "hit" end
    if positive(r.armor) then return "fury" end
    if positive(r.shield) then return "absorb" end
end

function M.new(game,A,R)
    local F={}
    local look,vector
    local impactSource,impactOwner
    local files={absorb="shield",fury="armor",hit="hull"}
    local spare,requested,logged={},{},{}
    local function warn(name,err)
        if A.warn then A.warn("ram-fx-"..name,"冲撞器视听反馈 "..name.."："..tostring(err)) end
    end
    local function protect(name,fn,...)
        local ok,result=pcall(fn,...)
        if not ok then warn(name,result);return nil end
        return result
    end
    local function vec(x,y,z)
        if not vector then vector=game.type("UnityEngine.Vector3") end
        return vector.__new(x,y,z)
    end
    local function load()
        if look then return look end
        -- One shared bank for all three devices, also available to manual
        -- contact without owning a device. Retry after asynchronous preload.
        local index=game.item("gof2_collision_damage:inertial_ram_1")
        if type(index)~="number" or index<0 then return nil end
        look=A.field(game.call("GoF2Remake.Flight.WeaponFx","Load",index),"rite")
        return look
    end
    local function gain() return R.config.soundVolume or 1 end
    local function size() return R.config.effectScale or 1 end
    local function clip(bank,slot)
        local clips=A.field(bank,slot)
        if type(clips)=="table" then return clips[1] end
        if clips then
            local ok,item=pcall(game.get,clips,0)
            if ok then return item end
            warn("clips-"..slot,item)
        end
    end
    local function sound(bank,slot,position,volume)
        if gain()<=0 then return true end
        local item=clip(bank,slot)
        if not item or not position then return false end
        game.call("GoF2Remake.Flight.Sfx","PlayAt",item,position,math.min(1,volume*gain()))
        return true
    end
    local function particles(bank,slot,position,transform,follow,scale)
        if size()<=0 then return end
        local part=A.field(A.field(bank,"spec"),slot)
        local rotation=A.field(transform,"rotation")
        if not part or not position or not rotation then return end
        return game.call(bank,"Play",part,position,rotation,vec(0,0,0),follow,scale*size())
    end
    local function kill(obj)
        if obj then protect("release",game.call,"UnityEngine.Object","Destroy",obj) end
    end
    -- A loose audio file is a fallback for game versions where the rite
    -- bank is still loading or its AudioClip[] does not reach the script.
    local function requestClip(bank,slot)
        if requested[slot] or not game.sound or clip(bank,slot) then return end
        local cache=spare
        game.sound("fx/"..files[slot]..".ogg",function(item)
            if cache~=spare then return end
            if item then cache[slot]=item else warn("clip-"..slot,"备用音频读取失败") end
        end)
        requested[slot]=true
    end
    function F.preload()
        if gain()<=0 or not game.sound then return end
        local bank=protect("bank",load)
        for slot in pairs(files) do protect("preload-"..slot,requestClip,bank,slot) end
    end
    local function discardImpactSource()
        local old=impactSource
        impactSource=nil;impactOwner=nil
        kill(old)
    end
    local function playLocal(player,item,level)
        if impactOwner~=player.object then discardImpactSource() end
        if not impactSource then
            impactSource=game.addComponent(player.object,"UnityEngine.AudioSource")
            if not impactSource then return false end
            impactOwner=player.object
            game.setField(impactSource,"playOnAwake",false)
            game.setField(impactSource,"spatialBlend",0)
            game.setField(impactSource,"loop",false)
            game.setField(impactSource,"volume",1)
            -- A cockpit transient must not lose its voice to nearby guns.
            -- This is NOT the engine loop: releasing thrust must not stop it.
            pcall(game.setField,impactSource,"priority",16)
        end
        if A.field(impactSource,"isActiveAndEnabled",true)==false then return false end
        game.call(impactSource,"PlayOneShot",item,level)
        return true
    end
    local function impactSound(player,bank,slot,point,force)
        if gain()<=0 then return true end
        local item=clip(bank,slot) or spare[slot]
        if not item then
            protect("preload-"..slot,requestClip,bank,slot)
            item=spare[slot]
        end
        if not item then warn("missing-"..slot,"命中声音暂不可用，回退至原生受击音");return false end
        local master=clamp(A.field("GoF2Remake.Data.Settings","SfxVolume",1),0,1)
        if master==0 then
            warn("muted","游戏音效音量为 0，命中音已静音。")
            return true
        end
        local gainAtSource=math.min(1,(0.84+0.16*force)*gain())
        local level=master*gainAtSource
        local localSound=game.addComponent and protect("one-shot",playLocal,player,item,level)
        if not localSound then
            discardImpactSource()
            -- PlayAt already multiplies by SfxVolume. Do not apply it twice.
            if not point then return false end
            game.call("GoF2Remake.Flight.Sfx","PlayAt",item,point,gainAtSource)
        end
        if not logged[slot] and A.log then
            logged[slot]=true
            A.log(string.format("冲撞命中音已提交 %s / %s / 音量 %.2f",files[slot],
                localSound and "座舱独立声道" or "原生空间声道",level))
        end
        return true
    end
    local function span(player)
        -- Reuse cached dimensions only. Never build new hull meshes for FX.
        local hull=A.nativeHull and A.nativeHull(player,true)
        local h=hull and hull.half
        if h and positive(h.z) and positive(h.x) then
            return clamp((h.z*0.65+h.x*0.35)/13,0.65,2.2)
        end
        return 1
    end
    local function enableEngine(s,bank)
        if gain()<=0 or not game.addComponent then return end
        local item=clip(bank,"loop")
        if not item then return end
        local source=game.addComponent(s.ship,"UnityEngine.AudioSource")
        if not source then return end
        s.engineAudio=source
        game.setField(source,"playOnAwake",false)
        game.setField(source,"spatialBlend",0)
        game.setField(source,"loop",true)
        game.setField(source,"clip",item)
        game.setField(source,"volume",0)
        game.call(source,"Play")
        s.engineNext=0
    end
    local function removeEngine(s)
        local source=s.engineAudio
        s.engineAudio=nil
        if source then protect("stop",game.call,source,"Stop");kill(source) end
    end
    function F.pause(s,paused)
        if not s.engineAudio or (s.enginePaused==true)==paused then return end
        s.enginePaused=paused
        local ok,err=pcall(game.call,s.engineAudio,paused and "Pause" or "UnPause")
        if not ok then removeEngine(s);warn("engine-pause",err) end
    end
    -- The game runs every particle. Only the moving loop needs its gain,
    -- pan and pitch refreshed, at most ten times a second while in a dash.
    function F.step(s,dt,drive)
        if not s.engineAudio then return end
        s.engineNext=(s.engineNext or 0)-dt
        if s.engineNext>0 then return end
        s.engineNext=0.10
        local ok,err=pcall(function()
            local fraction=clamp(drive/s.wanted,0,1)
            game.setField(s.engineAudio,"pitch",0.73+0.24*fraction+(s.spec.speed-360)/1800)
            game.call("GoF2Remake.Flight.Sfx","Place",s.engineAudio,A.field(s.player.transform,"position"),
                (0.09+0.18*fraction)*gain())
        end)
        if not ok then removeEngine(s);warn("engine",err) end
    end
    function F.charge(s)
        if size()<=0 and gain()<=0 then return true end
        F.preload()
        local bank=protect("bank",load)
        if not bank then return gain()<=0 end
        local tr=s.player.transform
        local p=A.field(tr,"position")
        s.fxScale=protect("span",span,s.player) or 1
        s.chargeFx=protect("charge",particles,bank,"start",p,tr,tr,s.fxScale)
        return protect("charge-audio",sound,bank,"vanish",p,0.46)
    end
    function F.launch(s)
        kill(s.chargeFx);s.chargeFx=nil
        if size()<=0 and gain()<=0 then return end
        local bank=protect("bank",load)
        if not bank then return end
        local tr=s.player.transform
        local p=A.field(tr,"position")
        local scale=(s.fxScale or 1)*(1+(s.spec.speed-360)/1200)
        protect("ignition",particles,bank,"appear",p,tr,nil,scale)
        protect("launch-audio",sound,bank,"appear",p,0.60)
        s.driveFx=protect("drive",particles,bank,"loop",p,tr,tr,scale)
        protect("engine",enableEngine,s,bank)
    end
    function F.finish(s,release)
        removeEngine(s)
        kill(s.chargeFx);kill(s.driveFx)
        s.chargeFx=nil;s.driveFx=nil
        if release and look and s.phase=="dashing" then
            local tr=s.player.transform
            local p=A.field(tr,"position")
            protect("release-fx",particles,look,"end",p,tr,nil,s.fxScale or 1)
            protect("release-audio",sound,look,"end",p,0.34)
        end
    end
    local function surfaceDistance(player,normal)
        local hull=A.nativeHull and A.nativeHull(player,true)
        if not hull or not hull.half or not hull.center then return end
        local h,c=hull.half,hull.center
        local dir=game.call(player.transform,"InverseTransformDirection",vec(normal.x,normal.y,normal.z))
        if not dir then return end
        local extent=math.huge
        for _,axis in ipairs({"x","y","z"}) do
            local d=A.field(dir,axis,0)
            if math.abs(d)>1e-6 and positive(h[axis]) then
                local offset=c[axis]*(hull.scale and hull.scale[axis] or 1)
                local distance=(offset+(d>0 and h[axis] or -h[axis]))/d
                if positive(distance) then extent=math.min(extent,distance) end
            end
        end
        if positive(extent) then return extent end
    end
    function F.impact(enemy,enemyReport,player,playerReport,speed,normal)
        -- Prefer the deepest verified enemy loss. If only the player lost
        -- points, represent that contact instead. Never infer from requests.
        local slot=layer(enemyReport)
        local loss=amount(enemyReport)
        if not slot then slot=layer(playerReport);loss=amount(playerReport) end
        if not slot or (gain()<=0 and size()<=0) then return true end
        local bank=protect("bank",load)
        local force=clamp(0.55*speed/425+0.45*math.sqrt(loss/300),0,1)
        local point=A.field(player.transform,"position")
        -- Audio remains independent of the collision face and particles.
        local played=protect("impact-audio-"..slot,impactSound,player,bank,slot,point,force)
        if bank and size()>0 then
            protect("impact-"..slot,function()
                local p=A.position(player)
                if not p then return end
                local scale=protect("span",span,player) or 1
                local reach=protect("contact",surfaceDistance,player,normal) or scale*10
                local at=vec(p.x+normal.x*reach,p.y+normal.y*reach,p.z+normal.z*reach)
                particles(bank,slot,at,player.transform,nil,(0.52+0.76*force)*math.sqrt(scale))
            end)
        end
        return played
    end
    function F.reset()
        discardImpactSource()
        look=nil;spare={};requested={};logged={}
    end
    return F
end
return M
