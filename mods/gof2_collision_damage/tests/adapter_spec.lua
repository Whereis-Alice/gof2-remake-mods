-- Real 1.0.1 adapter against a scene/API mock. No Unity or game launch.
local Adapter=require("lib.adapter")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function near(a,b) return math.abs(a-b)<1e-7 end
local function v(x,y,z) return {x=x,y=y,z=z} end
local objects={}
local function list(items)
    local handle=coroutine.create(function() end)
    objects[handle]={Count=#items,items=items}; return handle
end
local classes={}
local mode,scene="none","Space"
local level={}
local player
local counters={space=0,player=0,find=0,hull=0,measure=0,fields=0,sync=0}
local damage,logs,sfxEvents={},{},{}
local game={}
local function object(o)
    if type(o)=="string" then return classes[o] end
    return objects[o] or o
end
function game.field(o,k)
    counters.fields=counters.fields+1
    local data=object(o)
    if not data then error("missing object") end
    local value=rawget(data,k)
    if value==nil and data._private then value=data._private[k] end
    if value==nil then error("missing field "..k) end
    return value
end
function game.call(o,k,...)
    local data=object(o); local fn=data and data[k]
    if not fn then error("missing call "..k) end
    if type(o)=="string" then return fn(...) end
    return fn(data,...)
end
function game.setField(o,k,value) object(o)[k]=value end
function game.get(o,i) return object(o).items[i+1] end
function game.component(o,k)
    local owner=o.gameObject or o
    return owner._components and owner._components[k]
end
function game.type(name) return assert(classes[name]) end
function game.space() counters.space=counters.space+1; return level end
function game.player() counters.player=counters.player+1; return player end
function game.scene() return scene end
function game.multiplayer() return mode end
function game.find() counters.find=counters.find+1; return {} end
function game.log(...) logs[#logs+1]={...} end
function game.message(text) logs[#logs+1]={text} end
classes["UnityEngine.Vector3"]={__new=v}
classes["UnityEngine.Time"]={frameCount=1,deltaTime=0.016}
classes["UnityEngine.Physics"]={SyncTransforms=function() counters.sync=counters.sync+1 end}
classes["GoF2Remake.Data.Session"]={ShipIndex=7}
local ship={index=7,armor=207}
local db={Ship=function() counters.catalog=(counters.catalog or 0)+1; return ship end}
classes["GoF2Remake.Data.Database"]={Shared=db}
local impactAssets={hitShield={"shield-hit"},hitArmor={"armor-hit"},hitHull={"hull-hit"}}
classes["GoF2Remake.Flight.CombatAssets"]={
    Load=function() return impactAssets end,
    Pick=function(clips) return clips and clips[1] end,
}
classes["GoF2Remake.Flight.Sfx"]={PlayAt=function(clip,position,gain) sfxEvents[#sfxEvents+1]={clip=clip,position=position,gain=gain} end}
classes["GoF2Remake.Modding.ModShipKits"]={Armor=function(s) return s.armor end}
classes["GoF2Remake.Modding.ModCapitalShips"]={Measure=function()
    counters.measure=counters.measure+1; error("vertex measurement must never be used by 1.0.1")
end}
classes["GoF2Remake.World.PlayerHull"]={HullBounds=function(root,model)
    counters.hull=counters.hull+1
    check(root==model,"model-local bounds avoid double scale")
    return model.bounds or {center=v(1,2,3),extents=v(2,3,4)}
end}
local function model(name,position,scale,turn)
    local m={name=name,position=position,lossyScale=scale,forward=v(0,0,1)}
    m.right=turn and v(0,1,0) or v(1,0,0)
    m.up=turn and v(-1,0,0) or v(0,1,0)
    m.gameObject={transform=m}; return m
end
local function target(hull)
    local t={Alive=true,phased=false,invulnerable=false,isShip=true,hostileToPlayer=true,
        playerProof=false,radius=20,maxHp=hull,lastPlayerWeapon=27,lastNpcWeapon=31,
        hitpoints={maxHull=hull,hull=100,armor=600,shield=900,maxArmor=600,maxShield=900}}
    function t:Damage(amount,byNpc,normal)
        damage[#damage+1]={target=self,amount=amount,byNpc=byNpc,normal=normal,
            playerWeapon=self.lastPlayerWeapon,npcWeapon=self.lastNpcWeapon}
        if self.fail then error("synthetic damage failure") end
        if self.invulnerable or self.phased then return end
        self.received=(self.received or 0)+amount
        local hp=self.hitpoints
        local applied=amount*(self.damageScale or 1)
        local shield=math.min(hp.shield,applied);hp.shield=hp.shield-shield
        local remaining=applied-shield
        local armor=math.min(hp.armor,remaining);hp.armor=hp.armor-armor
        hp.hull=math.max(0,hp.hull-(remaining-armor))
        if self.onDamage then self.onDamage(self) end
    end
    return t
end
local playerTarget=target(500)
local health={Target=playerTarget,Hp=playerTarget.hitpoints,Dead=false}
local nativeBoxes=list({{center=v(1,2,3),size=v(4,6,8)},{center=v(-1,0,-2),size=v(2,2,2)}})
local collision={off=false,cloak={Phasing=false},mining={State="Idle"},docking={Busy=false},hullBoxes=nativeBoxes}
player={isActiveAndEnabled=true,externalControl=false,inputLocked=false,
    transform={position=v(10,20,30)},visualModel=model("player",v(11,21,31),v(2,3,4),true)}
function player:GetInstanceID() return 1 end
player._components={["GoF2Remake.Flight.PlayerHealth"]=health,["GoF2Remake.Flight.PlayerCollision"]=collision}
level.Player=player
local function npc(id,index,name,position,scale)
    local t=target(700); local m=model(name,position,scale,false)
    local o={isActiveAndEnabled=true,Target=t,Spec={ship=index},transform={position=position},_private={modelGo=m.gameObject}}
    function o:GetInstanceID() return id end
    o._components={["GoF2Remake.Flight.Target"]=t}
    return o,t,m
end
local npc1,t1,m1=npc(2,44,"fighter",v(100,0,0),v(1,2,3))
local npc2,t2,m2=npc(3,44,"fighter",v(200,0,0),v(2,1,1))
local npc3,t3,m3=npc(4,44,"fighter",v(300,0,0),v(1,2,3))
local A=Adapter.new(game)
check(A.active({enabled=true}),"single player space enabled")
local pa=A.player()
check(pa and pa.object==player and pa.target==playerTarget,"player component cached")
check(A.player()==pa and counters.player==0,"level.Player avoids global player search")
for i=1,100 do A.active({enabled=true}) end
check(A.active({enabled=true}) and counters.space==1,"100 repeated checks search game.space only once per scene")
local function nextFrame() classes["UnityEngine.Time"].frameCount=classes["UnityEngine.Time"].frameCount+1 end
mode="client"; nextFrame(); check(not A.active({enabled=true}),"client excluded")
mode="host"; nextFrame(); check(not A.active({enabled=true}),"host excluded")
mode="none"; scene="Station"; nextFrame(); check(not A.active({enabled=true}),"station excluded")
scene="Space"; nextFrame(); check(A.active({enabled=true}) and not A.active({enabled=false}),"configuration off works in same frame")
check(A.playerAllowed(pa),"ordinary player allowed")
for _,test in ipairs({
    {collision,"off",true},{collision.cloak,"Phasing",true},{playerTarget,"phased",true},
    {collision.mining,"State","Mining"},{collision.docking,"Busy",true},{player,"inputLocked",true}}) do
    local owner,key,value=test[1],test[2],test[3]; local old=owner[key]
    owner[key]=value; check(not A.playerAllowed(pa),"player guard "..key); owner[key]=old
end
local pose=A.pose(pa)
check(pose and #pose.shapes==2,"native player slice boxes reused")
check(counters.hull==0 and counters.measure==0,"native slices never inspect mesh vertices")
check(near(pose.shapes[1].center.x,5) and near(pose.shapes[1].center.y,23) and near(pose.shapes[1].center.z,43),"native slices transformed once")
check(pose.shapes[1].half.x==4 and pose.shapes[1].half.y==9 and pose.shapes[1].half.z==16,"scale applied once")
check(pose.position.x==10 and pose.baseHull==500,"live maximum hull replaces the unmodified catalog hull")
local live=health.Hp
health.Hp={hull=241,maxHull=327,armor=50,maxArmor=160,shield=264,maxShield=280}
local impact=A.collisionSnapshot(pa)
check(impact.maxHull==327 and impact.maxArmor==160 and impact.hull==241,
    "player configuration follows PlayerHealth even if a different target pool is attached")
check(A.baseHull(pa)+A.baseArmor(pa)==487 and counters.catalog==nil,
    "reinforced hull and installed armor count once, without catalog or shield points")
health.Hp.maxHull=367; health.Hp.maxArmor=200
check(A.baseHull(pa,impact)+A.baseArmor(pa,impact)==487,
    "the captured maxima cannot drift while the damage request is being built")
check(A.baseHull(pa)+A.baseArmor(pa)==567,"subsequent impacts see changed maxima")
health.Hp=nil
check(A.baseHull(pa)==500 and A.baseArmor(pa)==600,"target pools cover an absent PlayerHealth.Hp")
playerTarget.hitpoints=nil
check(A.baseHull(pa)==500 and A.baseArmor(pa)==0 and A.collisionSnapshot(pa).maxHull==-1,
    "missing live pools use native target.maxHp without fabricating HUD maxima")
playerTarget.hitpoints=live; health.Hp=live
playerTarget.hitpoints.maxArmor=99999; playerTarget.hitpoints.maxShield=999999
check(A.baseHull(pa)==500,"defense equipment does not alter the hull maximum")
check(A.baseArmor(pa)==99999,"player maximum armor is read separately from shield")
A.pose(pa); check(counters.hull==0,"player geometry cache reused")
local a1,a2,a3=A.npc(npc1),A.npc(npc2),A.npc(npc3)
check(a1.model==m1 and a1.spec.ship==44,"private NPC model via explicit field")
check(A.npcAllowed(a1),"hostile fighter allowed")
for _,test in ipairs({{t1,"hostileToPlayer",false},{t1,"playerProof",true},{npc1,"IsWingman",true},{npc1,"IsTurret",true},{npc1,"Hidden",true}}) do
    local owner,key,value=test[1],test[2],test[3]; local old=owner[key]
    owner[key]=value; check(not A.npcAllowed(a1),"NPC guard "..key); owner[key]=old
end
npc1.IsFixed=true; check(not A.npcAllowed(a1),"fixed scenery excluded")
npc1.Spec.modCapital=true; check(A.npcAllowed(a1),"explicit capital accepted"); npc1.IsFixed=false
local p1=A.pose(a1)
check(p1 and #p1.shapes==1 and counters.hull==1,"NPC model uses one bounds proxy")
check(counters.measure==0,"NPC bounds never sample vertices")
check(p1.shapes[1].center.x==101 and p1.shapes[1].half.y==6,"NPC proxy respects model scale")
local p2=A.pose(a2)
check(p2==nil and counters.hull==1,"new templates limited to one each frame")
local p3=A.pose(a3)
check(p3 and counters.hull==1 and a1.localBoxes==a3.localBoxes,"same-template geometry reused inside budget")
nextFrame(); p2=A.pose(a2)
check(p2 and counters.hull==2,"deferred template builds next frame")
check(p2.shapes[1].center.x==202 and p2.shapes[1].half.x==4,"different scales cached separately")
t1.hitpoints.hull=1; t1.hitpoints.maxArmor=50000; t1.hitpoints.maxShield=90000
check(A.baseHull(a1)==700,"NPC maximum hull reference stable")
check(A.baseArmor(a1)==50000,"NPC maximum armor is read separately from shield")
local soundsBefore=#sfxEvents
check(A.ramImpact(a1,{total=5,shield=5,armor=0,hull=0}) and sfxEvents[#sfxEvents].clip=="shield-hit",
    "enemy shield damage plays the original shield impact sound in space")
check(sfxEvents[#sfxEvents].gain==1.6,"enemy collision sound gets a modest audibility boost")
check(A.ramImpact(a1,{total=5,shield=0,armor=5,hull=0}) and sfxEvents[#sfxEvents].clip=="armor-hit",
    "enemy armor damage plays the original armor impact sound in space")
check(A.ramImpact(a1,{total=5,shield=0,armor=0,hull=5}) and sfxEvents[#sfxEvents].clip=="hull-hit",
    "enemy hull damage plays the original hull impact sound in space")
check(not A.ramImpact(a1,{total=0,shield=0,armor=0,hull=0}) and #sfxEvents==soundsBefore+3,
    "no enemy impact sound plays when native pools report no actual damage")
local probe=A.probe(a1)
check(probe and probe.position.x==100 and probe.radius>0,"cheap probe needs no new geometry")
check(A.near(a1,pa,{activeRangeMeters=500}),"near radius considered")
npc1.transform.position=v(10000,0,0); check(not A.near(a1,pa,{activeRangeMeters=500}),"far radius rejected")
npc1.transform.position=v(100,0,0)
local shipObjects={npc1,npc2,npc3}
for i=5,270 do shipObjects[#shipObjects+1]=npc(i,55,"far",v(10000+i,0,0),v(1,1,1)) end
local ships=list(shipObjects); level.Traffic={Ships=ships}
local rows=A.npcs(0)
check(#rows==#shipObjects,"registry includes late entries beyond 256")
check(counters.find==0,"native Traffic list avoids global NPC search")
check(A.npcs(0.1)==rows,"registry copy cached between refreshes")
local added=npc(999,56,"spawn",v(0,0,0),v(1,1,1))
table.insert(objects[ships].items,added); objects[ships].Count=objects[ships].Count+1
check(#A.npcs(0.1)==#shipObjects,"changed Count refreshes immediately")
check(A.damage(a1,25,false,v(1,0,0)),"player-owned physical hit")
local hit=damage[#damage]
check(hit.playerWeapon==-1 and t1.lastPlayerWeapon==27,"weapon coefficient isolated and restored")
check(hit.target==t1 and hit.amount==25 and not hit.byNpc and hit.normal.x==1,"damage metadata and vector preserved")
local details=A.damage(a1,40,false,v(1,0,0))
check(type(details)=="table","damage reports a synchronous pool delta")
check(details.shield==40 and details.armor==0 and details.hull==0 and details.total==40,
    "damage report separates shield loss from armor and hull")
local configuration=A.collisionSnapshot(a1)
check(configuration.shield==t1.hitpoints.shield and configuration.maxShield==t1.hitpoints.maxShield
    and configuration.armor==t1.hitpoints.armor and configuration.maxArmor==t1.hitpoints.maxArmor
    and configuration.hull==t1.hitpoints.hull and configuration.maxHull==t1.hitpoints.maxHull,
    "diagnostic snapshot reads all current and maximum native health pools")
local cachedShield=configuration.shield
t1.hitpoints.shield=t1.hitpoints.shield-1
check(configuration.shield==cachedShield,"snapshot is an independent numeric copy of pre-impact pools")
local beforeReceived=t1.received
t1.invulnerable=true
details=A.damage(a1,40,false,v(1,0,0))
check(details.total==0 and details.shield==0 and details.armor==0 and details.hull==0 and t1.received==beforeReceived,
    "damage report shows an invulnerable target took no pool loss")
t1.invulnerable=false
t1.hitpoints.shield=10;t1.hitpoints.armor=20;t1.hitpoints.hull=100
details=A.damage(a1,50,false,v(1,0,0))
check(details.shield==10 and details.armor==20 and details.hull==20 and details.total==50,
    "actual collision report follows native shield then armor then hull overflow")
t1.hitpoints.shield=100;t1.damageScale=0.5
details=A.damage(a1,40,false,v(1,0,0))
check(details.shield==20 and details.total==20,"native target modifiers change actual loss without changing the request")
t1.damageScale=nil
check(A.damage(a1,30,true,v(-1,0,0)),"NPC-owned physical hit")
hit=damage[#damage]
check(hit.npcWeapon==-1 and hit.playerWeapon==27 and t1.lastNpcWeapon==31,"NPC metadata restored independently")
t1.fail=true; check(not pcall(A.damage,a1,20,false,v(1,0,0)),"damage error propagates to fail-stop guard")
check(t1.lastPlayerWeapon==27,"error restores weapon metadata"); t1.fail=false
local previous=#damage; t1.phased=true
check(A.damage(a1,20,false,v(1,0,0)) and #damage==previous,"phased target not damaged"); t1.phased=false
t1.invulnerable=true; local received=t1.received
check(A.damage(a1,20,false,v(1,0,0)) and t1.received==received,"authoritative invulnerability respected"); t1.invulnerable=false
t1.hitpoints.shield=0;t1.hitpoints.armor=0;t1.hitpoints.hull=10
t1.onDamage=function(t) t.Alive=false end
details=A.damage(a1,20,false,v(1,0,0))
check(details.total==10 and details.hull==10 and details.shield==0 and details.armor==0,
    "synchronous death reports remaining pool loss rather than overkill request")
check(t1.lastPlayerWeapon==27,"source restored after synchronous death")
check(not A.alive(a1),"dead actor excluded")
local savedHp=t2.hitpoints
t2.onDamage=function(t) t.hitpoints=nil end
check(A.damage(a2,20,false,v(1,0,0))==true,"unreadable post-damage pools do not invent actual loss")
t2.hitpoints=savedHp;t2.onDamage=nil
local originalDamage=t2.Damage;t2.Damage=function() end;t2.hitpoints={shield=100,armor=0,hull="invalid"}
check(A.damage(a2,20,false,v(1,0,0))==true,"incomplete or invalid pool values are not reported as known loss")
t2.hitpoints=savedHp;t2.Damage=originalDamage
local oldMaxArmor=t2.hitpoints.maxArmor;t2.hitpoints.maxArmor=nil
check(A.collisionSnapshot(a2).maxArmor==-1,"missing maximum health is unknown instead of a fabricated zero")
t2.hitpoints.maxArmor=oldMaxArmor
t2.forwardTo={};t2.hitpoints.shield=100
local forwardedBefore=t2.received
check(A.damage(a2,20,false,v(1,0,0))==true and t2.received==forwardedBefore+20,
    "forwarded targets still receive native damage but do not report the local pool as the recipient loss")
t2.forwardTo=nil
check(A.obstacleTarget({gameObject=npc1})==t1,"native obstacle maps to Target")
A.place(pa,v(3,4,5)); check(player.transform.position.x==3 and player.transform.position.z==5,"position writes CLR vector")
A.sync(); check(counters.sync==1,"physics synchronization")
A.reset(); check(next(A.actors)==nil and next(A.templates)==nil,"scene frees actor and geometry caches")
return {checks=checks}
