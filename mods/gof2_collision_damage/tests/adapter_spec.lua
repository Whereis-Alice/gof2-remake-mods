-- Exercise the actual bridge against a scene/API mock, including private fields
-- and non-table C#-style collections. No game is launched by this test.
local adapterModule=require("lib.adapter")
local checks=0
local function check(value,message)
    checks=checks+1
    assert(value,message or ("adapter check "..checks.." failed"))
end
local function near(a,b) return math.abs(a-b)<1e-7 end
local function v(x,y,z) return {x=x,y=y,z=z} end
local registry={}
local function collection(items)
    -- A non-table handle ensures adapter.list uses Count / game.get, rather
    -- than accidentally passing because the mock is an ordinary Lua array.
    local handle=coroutine.create(function() end)
    registry[handle]={Count=#items,items=items}
    return handle
end
local identity={x=0,y=0,z=0,w=1}
local measureCalls,syncCalls,damageCalls=0,0,{}
local logs={}
local classes={}
local mode,scene,level="none","Space",{}
local currentPlayer
local game={}
local function resolve(object)
    if type(object)=="string" then return classes[object] end
    return registry[object] or object
end
function game.field(object,name)
    local objectValue=resolve(object)
    if not objectValue then error("object missing") end
    local value=objectValue[name]
    if value==nil and objectValue._private then value=objectValue._private[name] end
    if value==nil then error("unknown member "..name) end
    return value
end
function game.setField(object,name,value)
    local objectValue=resolve(object)
    if objectValue._private and objectValue._private[name]~=nil then objectValue._private[name]=value
    else objectValue[name]=value end
end
function game.call(object,name,...)
    local objectValue=resolve(object)
    local fn=objectValue and objectValue[name]
    if not fn then error("missing method "..name) end
    if type(object)=="string" then return fn(...) end
    return fn(objectValue,...)
end
function game.get(object,index) return resolve(object).items[index+1] end
function game.component(object,name)
    local owner=object.gameObject or object
    return owner._components and owner._components[name]
end
function game.type(name) return assert(classes[name],"unknown class "..name) end
function game.player() return currentPlayer end
function game.space() return level end
function game.multiplayer() return mode end
function game.scene() return scene end
function game.log(...) logs[#logs+1]={...} end
function game.message(text) logs[#logs+1]={text} end
classes["UnityEngine.Vector3"]={__new=v}
classes["UnityEngine.Quaternion"]={get_identity=function() return identity end,identity=identity}
classes["UnityEngine.Time"]={frameCount=42,deltaTime=0.016}
classes["UnityEngine.Physics"]={SyncTransforms=function() syncCalls=syncCalls+1 end}
local shipData={index=7,armor=320}
local database={Ship=function(_,index) check(index==7,"player ship key passed to database"); return shipData end}
classes["GoF2Remake.Data.Database"]={Shared=database}
classes["GoF2Remake.Data.Session"]={ShipIndex=7}
classes["GoF2Remake.Modding.ModShipKits"]={Armor=function(ship,fallback)
    check(ship==shipData and fallback==0,"base hull comes from the ship data, not equipment pools")
    return ship.armor
end}
local volumes={
    {sphere=false,centre=v(1,2,3),half=v(2,3,4)},
    {sphere=false,centre=v(-1,0,-2),half=v(1,1,1)}}
classes["GoF2Remake.Modding.ModCapitalShips"]={Measure=function(modelObject,q)
    check(modelObject and modelObject.isModel and q==identity,"Measure gets a model GameObject and identity frame")
    measureCalls=measureCalls+1
    return collection(modelObject.volumes or volumes)
end}
local function model(name,position,scale,turn)
    local transform={name=name,position=position,lossyScale=scale}
    if turn then transform.right=v(0,1,0); transform.up=v(-1,0,0)
    else transform.right=v(1,0,0); transform.up=v(0,1,0) end
    transform.forward=v(0,0,1)
    transform.gameObject={isModel=true,transform=transform}
    return transform
end
local function target(hull)
    local t={Alive=true,phased=false,invulnerable=false,isShip=true,hostileToPlayer=true,
        radius=20,maxHp=hull,lastPlayerWeapon=27,lastNpcWeapon=31,
        hitpoints={maxHull=hull,hull=100,maxArmor=600,armor=600,maxShield=900,shield=900}}
    function t:Damage(amount,byNpc,normal)
        damageCalls[#damageCalls+1]={target=self,amount=amount,byNpc=byNpc,normal=normal,
            playerWeapon=self.lastPlayerWeapon,npcWeapon=self.lastNpcWeapon}
        if self.failDamage then error("synthetic damage failure") end
        if self.invulnerable or self.phased then return end
        self.received=(self.received or 0)+amount
        if self.onDamage then self.onDamage(self) end
    end
    return t
end
local playerTarget=target(500)
local playerHealth={Target=playerTarget,Dead=false}
local playerCollision={off=false,cloak={Phasing=false},mining={State="Idle"},docking={Busy=false}}
local player={isActiveAndEnabled=true,externalControl=false,inputLocked=false,
    transform={position=v(10,20,30)},visualModel=model("player_hull",v(11,21,31),v(2,3,4),true)}
function player:GetInstanceID() return 1 end
player._components={["GoF2Remake.Flight.PlayerHealth"]=playerHealth,
    ["GoF2Remake.Flight.PlayerCollision"]=playerCollision}
currentPlayer=player
local function npc(id,index,name,position,scale)
    local t=target(700)
    local m=model(name,position,scale,false)
    local object={isActiveAndEnabled=true,Target=t,Spec={ship=index},
        transform={position=position},_private={modelGo=m.gameObject}}
    function object:GetInstanceID() return id end
    object._components={["GoF2Remake.Flight.Target"]=t}
    return object,t,m
end
local npc1,npcTarget1,npcModel1=npc(2,44,"custom_hull",v(100,0,0),v(1,2,3))
local npc2,npcTarget2,npcModel2=npc(3,44,"custom_hull",v(200,0,0),v(2,1,1))
local A=adapterModule.new(game)
local pa=A.player()
check(pa and pa.object==player and pa.target==playerTarget and pa.collision==playerCollision,"player scene components discovered")
check(A.player()==pa,"player actor identity cached")
check(A.id(player)==1 and A.frame()==42 and near(A.dt(),0.016),"Unity object and frame data")
check(A.active({enabled=true}),"single-player space enabled")
mode="client"; check(not A.active({enabled=true}),"multiplayer client excluded")
mode="host"; check(not A.active({enabled=true}),"multiplayer host excluded")
mode="none"; scene="Station"; check(not A.active({enabled=true}),"station scene excluded")
scene="Space"; check(not A.active({enabled=false}),"explicit off")
check(A.playerAllowed(pa),"ordinary player eligible")
playerCollision.off=true; check(not A.playerAllowed(pa),"launch collision off respected"); playerCollision.off=false
playerCollision.cloak.Phasing=true; check(not A.playerAllowed(pa),"phase cloak excluded"); playerCollision.cloak.Phasing=false
playerTarget.phased=true; check(not A.alive(pa),"phased target excluded"); playerTarget.phased=false
playerCollision.mining.State="Mining"; check(not A.playerAllowed(pa),"mining excluded"); playerCollision.mining.State="Idle"
playerCollision.docking.Busy=true; check(not A.playerAllowed(pa),"docking excluded"); playerCollision.docking.Busy=false
player.inputLocked=true; check(not A.playerAllowed(pa),"cinematic input lock excluded"); player.inputLocked=false

local ppose=A.pose(pa)
check(ppose and #ppose.shapes==2 and measureCalls==1,"real measurement collections translated into two shapes")
local pbox=ppose.shapes[1]
check(near(pbox.center.x,5) and near(pbox.center.y,23) and near(pbox.center.z,43),"model offset, rotation and signed scale transform local center")
check(near(pbox.half.x,4) and near(pbox.half.y,9) and near(pbox.half.z,16),"world OBB half sizes include model scale once")
check(pbox.axes[1].y==1 and pbox.axes[2].x==-1 and pbox.axes[3].z==1,"model axes used for OBB frame")
check(ppose.position.x==10 and ppose.position.y==20 and ppose.position.z==30,"movement position belongs to ship root")
check(ppose.baseHull==320,"base hull excludes current maximum hull upgrades")
playerTarget.hitpoints.maxArmor=9999; playerTarget.hitpoints.maxShield=99999
check(A.baseHull(pa)==320,"extra armor and shield do not raise the damage reference")
A.pose(pa); check(measureCalls==1,"same player model measured once")

local na1,na2=A.npc(npc1),A.npc(npc2)
check(na1 and na1.model==npcModel1 and na1.spec.ship==44,"private NPC model discovered through game.field")
check(A.npcAllowed(na1),"hostile NPC eligible")
npcTarget1.hostileToPlayer=false; check(not A.npcAllowed(na1),"friendly NPC excluded"); npcTarget1.hostileToPlayer=true
npc1.IsWingman=true; check(not A.npcAllowed(na1),"wingman excluded"); npc1.IsWingman=false
npc1.IsTurret=true; check(not A.npcAllowed(na1),"attached turret excluded"); npc1.IsTurret=false
npc1.IsFixed=true; check(not A.npcAllowed(na1),"fixed environment object excluded")
npc1.Spec.modCapital=true; check(A.npcAllowed(na1),"explicit mod capital hull accepted"); npc1.IsFixed=false
local npose1,npose2=A.pose(na1),A.pose(na2)
check(npose1 and npose2 and measureCalls==2,"same-class NPC model cache reused across instances")
check(na1.localBoxes==na2.localBoxes,"shared cache contains local geometry")
check(npose1.shapes[1].center.x==101 and npose2.shapes[1].center.x==202,"cached boxes retain each instance position and scale")
check(npose1.shapes[1].half.y==6 and npose2.shapes[1].half.y==3,"instance scales remain independent")
npcTarget1.hitpoints.hull=1; npcTarget1.hitpoints.maxArmor=50000; npcTarget1.hitpoints.maxShield=90000
check(A.baseHull(na1)==700,"NPC damage reference uses configured maximum hull only")
check(A.near(na1,pa,{activeRangeMeters=500}),"nearby hostile ship considered")
npc1.transform.position=v(10000,0,0); check(not A.near(na1,pa,{activeRangeMeters=500}),"distant NPC excluded")
npc1.transform.position=v(100,0,0)
local many,_,manyModel=npc(4,45,"many_slices",v(0,0,0),v(1,1,1))
manyModel.gameObject.volumes={}
for i=1,10 do manyModel.gameObject.volumes[i]={sphere=false,centre=v(i,0,0),half=v(1,1,1)} end
check(#A.pose(A.npc(many)).shapes==8,"shape measurement capped to eight slices")

check(A.damage(na1,25,false,v(1,0,0)),"normal Target.Damage invocation succeeds")
local d=damageCalls[#damageCalls]
check(d.target==npcTarget1 and d.amount==25 and d.byNpc==false and d.normal.x==1,"damage amount, source class and vector passed through")
check(d.playerWeapon==-1 and npcTarget1.lastPlayerWeapon==27,"previous player weapon suppressed and restored")
check(npcTarget1.received==25,"normal damage path applied by target")
check(A.damage(na1,30,true,v(-1,0,0)),"NPC-owned collision damage")
d=damageCalls[#damageCalls]
check(d.npcWeapon==-1 and d.playerWeapon==27 and npcTarget1.lastNpcWeapon==31,"NPC weapon cleared without changing player weapon")
npcTarget1.failDamage=true
local damageOk=pcall(A.damage,na1,20,false,v(1,0,0))
check(not damageOk,"damage exception propagates to the main fail-stop guard")
check(npcTarget1.lastPlayerWeapon==27,"weapon restored after Target.Damage exception")
npcTarget1.failDamage=false
local previousCalls=#damageCalls
npcTarget1.phased=true
check(A.damage(na1,20,false,v(1,0,0)) and #damageCalls==previousCalls,"phased target never receives bridge damage")
npcTarget1.phased=false
npcTarget1.invulnerable=true
local received=npcTarget1.received
check(A.damage(na1,20,false,v(1,0,0)) and npcTarget1.received==received,"target's authoritative invulnerability is retained")
check(npcTarget1.lastPlayerWeapon==27,"invulnerable hit still restores source metadata")
npcTarget1.invulnerable=false
npcTarget1.onDamage=function(t) t.Alive=false end
check(A.damage(na1,20,false,v(1,0,0)) and npcTarget1.lastPlayerWeapon==27,"source restored after synchronous death callback")
check(not A.alive(na1),"dead target excluded from later settlement")
local obstacle={gameObject=npc1}
check(A.obstacleTarget(obstacle)==npcTarget1,"obstacle owner maps back to NPC target")
A.place(pa,v(3,4,5)); check(player.transform.position.x==3 and player.transform.position.z==5,"position correction uses Vector3 and transform setter")
A.sync(); check(syncCalls==1,"physics transform synchronization called")
A.reset(); check(next(A.actors)==nil and next(A.templates)==nil,"scene reset clears actor and geometry caches")
return {checks=checks}
