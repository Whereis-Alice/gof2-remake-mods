-- Contact-driven runtime and installed main, using native API mocks.
local function run(Runtime,geometry,balance,mainSource)
 local checks=0
 local function check(ok,message) checks=checks+1; assert(ok,message) end
 local function near(a,b,message) check(math.abs(a-b)<1e-7,message) end
 local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
 local function fixture()
  local f={frame=1,dt=0.1,mode="none",scene="Space",damage={},places={},feedback=0,
   originals=0,resets=0,queries=0,playerReads=0,allowedReads=0,contacts={},logs={}}
  f.player={id=1,object={},collision={},target={},kind="player",alive=true,allowed=true,baseHull=1000,position=v(),velocity=v(100)}
  f.enemy={id=2,object={},target={},spec={ship=42},kind="npc",alive=true,hostile=true,baseHull=1000,position=v(21),velocity=v()}
  local c={enabled=true,minSpeed=10,damageDivisor=500,exponent=1.5,maxDamageFraction=0.5,
   minMass=0.5,maxMass=4,referenceSize=20,graceSeconds=0.5,releaseSeconds=0.12,
   teleportSpeedMps=3000,maxSweepMeters=300,separationSkinMeters=0.02,maxNativeTests=16,maxCandidates=8,massOverrides={},debug=false}
  local A={}
  function A.frame() return f.frame end
  function A.dt() return f.dt end
  function A.active(config) return config.enabled and f.scene=="Space" and f.mode=="none" end
  function A.player() f.playerReads=f.playerReads+1; return f.player end
  function A.id(o) if o==f.player.collision or o==f.player.object then return 1 end; return o.id or tostring(o) end
  function A.playerAllowed(p) f.allowedReads=f.allowedReads+1; return p and p.allowed and p.alive end
  function A.npcAllowed(a) return a and a.alive and a.hostile and not a.wingman end
  function A.npc(o) return o==f.enemy.object and f.enemy or nil end
  function A.component(t,class) return t==f.enemy.target and class:find("NpcShip",1,true) and f.enemy.object or nil end
  function A.field(o,k,default) local value=type(o)=="table" and o[k] or nil; if value~=nil then return value end; return default end
  function A.position(a) return v(a.position.x,a.position.y,a.position.z) end
  function A.nativePlayerVelocity() return f.player.velocity end
  function A.nativeNpcVelocity(a) return a.velocity or v() end
  function A.nativeMass(a) return a.mass or 1 end
  function A.baseHull(a) return a.baseHull end
  function A.obstacleTarget(o) return o.target end
  function A.nativeSupplement() f.queries=f.queries+1; A.lastNativeQueries=1; A.lastNativeTests=#f.contacts; return f.contacts end
  function A.nativeOverlap() return f.contacts,#f.contacts end
  function A.nativeSweep() return f.contacts,#f.contacts end
  function A.nativeRecheck(c) return c.normal,c.depth end
  function A.nativeApply(p,collision,c,n,depth)
   f.places[#f.places+1]={actor=p,contact=c}
   if c.stop then p.position=c.stop elseif n and depth then p.position=v(p.position.x+n.x*depth,p.position.y+n.y*depth,p.position.z+n.z*depth) end
  end
  function A.nativeSmepContact() return f.smepMatch and f.enemy or nil,f.smepMatch and v(-1) or nil end
  function A.nativeReset() end
  function A.damage(a,amount,byNpc,normal)
   f.damage[#f.damage+1]={actor=a,amount=amount,byNpc=byNpc,normal=normal}
   if a.remaining then a.remaining=a.remaining-amount; if a.remaining<=0 then a.alive=false end end
   if f.onDamage then f.onDamage(a) end
   return true
  end
  function A.pushFeedback() f.feedback=f.feedback+1 end
  function A.reset() f.resets=f.resets+1 end
  function A.log(t) f.logs[#f.logs+1]=t end
  function A.notice(t) A.log(t) end
  function A.warn(_,t) A.log(t) end
  local r=Runtime.new(A,c,geometry,balance); r.ready=true
  f.adapter,f.runtime,f.config=A,r,c
  function f.next(contact)
   f.frame=f.frame+1
   r.nativeUpdate(function(self)
    f.originals=f.originals+1
    r.pushHulls(function()
     if contact then
      r.noteSolid({target=f.enemy.target},true)
      r.ram(function() f.ramOriginal=(f.ramOriginal or 0)+1 end,self,v(-1))
     end
    end,self,{},false)
   end,f.player.collision)
   -- Unity native Update precedes the mod's registered lateUpdate tick.
   r.tick(f.dt)
  end
  return f
 end
 local f=fixture(); f.next(true)
 local dp,dn=balance.calculate(100,1,1,1000,1000,f.config)
 check(#f.damage==2,"native enemy contact settles both ships")
 near(f.damage[1].amount,dn,"enemy uses balanced damage")
 near(f.damage[2].amount,dp,"player uses balanced damage")
 check(f.damage[1].actor==f.enemy and not f.damage[1].byNpc,"player-owned ram attribution")
 check(f.damage[2].actor==f.player and f.damage[2].byNpc,"player harm remains NPC damage")
 check((f.ramOriginal or 0)==0,"custom enemy ram does not also call original player damage")
 check(f.originals==1 and f.runtime.nativeContext==nil,"native Update runs once and clears context")
 f.next(true); check(#f.damage==2,"continuous contact is latched")
 for i=1,6 do f.next(false) end
 f.next(true); check(#f.damage==4,"separation and grace allow a new hit")
 f=fixture(); f.player.velocity=v(); f.enemy.velocity=v(-200); f.enemy.remaining=10; f.next(true)
 check(#f.damage==2 and f.damage[1].byNpc and not f.enemy.alive,"NPC suicide is not a player kill")
 for _,flag in ipairs({"hostile","wingman"}) do
  f=fixture(); if flag=="hostile" then f.enemy.hostile=false else f.enemy.wingman=true end
  f.next(true); check(#f.damage==0 and f.ramOriginal==1,"friendly contact retains native fallback")
 end
 f=fixture(); f.next(false)
 local original=0
 f.runtime.nativeUpdate(function(self)
  f.runtime.scoped(function()
   f.runtime.noteSolid({target=nil},true)
   f.runtime.ram(function() original=original+1 end,self,v(-1))
  end,self,"hulls")
 end,f.player.collision)
 check(original==1 and #f.damage==0,"environment ram is untouched")
 f=fixture(); f.runtime.tick(0.1)
 f.runtime.nativeUpdate(function(self)
  f.runtime.scoped(function()
   f.runtime.noteVolume({target=f.enemy.target})
   f.runtime.ram(function() error("enemy volume must not double native damage") end,self,v(-1))
  end,self,"volumes")
 end,f.player.collision)
 check(#f.damage==2,"native volume context resolves the matching enemy")
 check(f.runtime.target==nil and f.runtime.path==nil,"volume context does not leak")
 f=fixture(); f.contacts={{actor=f.enemy,normal=v(-1),depth=2,t=1}}
 f.next(false); check(#f.damage==2 and #f.places==1 and f.feedback==1,"native supplement settles and applies once")
 f=fixture(); f.contacts={{actor=f.enemy,normal=v(-1),depth=0,t=0.3,stop=v(7)}}
 f.next(false); check(#f.damage==2 and f.player.position.x==7,"high-speed native sweep stop preserved")
 f=fixture(); f.player.velocity=v(10000); f.contacts={{actor=f.enemy,normal=v(-1),depth=0,t=0.1,stop=v(9)}}
 f.next(false); check(#f.damage==0 and f.runtime.statistics.teleports==1,"extreme travel is not collision damage")
 check(f.player.position.x==9,"extreme landing still follows native contact correction")
 f=fixture(); f.contacts={{actor=f.enemy,normal=v(-1),depth=1,t=1}}
 f.onDamage=function() f.runtime.reset(true) end
 f.next(false); check(#f.damage==1 and #f.places==0 and f.feedback==0,"synchronous scene reset aborts stale correction")
 f=fixture(); f.player.remaining=10
 f.onDamage=function(a) if a==f.player and not a.alive then f.runtime.reset(true) end end
 f.contacts={{actor=f.enemy,normal=v(-1),depth=1,t=1}}; f.next(false)
 check(#f.damage==2 and #f.places==0 and f.feedback==0,"player death stops later native supplement work")
 f=fixture(); local calls=0
 local ok=pcall(f.runtime.nativeUpdate,function() calls=calls+1; error("native failure") end,f.player.collision)
 check(not ok and calls==1 and f.runtime.nativeContext==nil,"original failure runs once and clears context")
 ok=pcall(f.runtime.scoped,function() error("scope failure") end,f.player.collision,"hulls")
 check(not ok and f.runtime.path==nil and f.runtime.target==nil,"failed contact scope restored")
 f=fixture(); f.dt=0; f.next(true)
 check(#f.damage==0 and f.ramOriginal==1,"paused native callbacks cannot settle stale velocity")
 f=fixture(); f.dt=0.5; f.next(true)
 check(#f.damage==0 and f.ramOriginal==1,"long frame gap retains native behavior")
 f=fixture(); f.next(true); local pair=f.runtime.pairs["1:2"]; local clock=f.runtime.clock
 f.dt=0; for i=1,10 do f.next(true) end
 check(f.runtime.clock==clock and f.runtime.pairs["1:2"]==pair and pair.latched,"pause preserves clock, grace and collision latch")
 f.dt=0.1; f.next(true); check(#f.damage==2,"resume after pause cannot redamage continuous contact")
 f=fixture(); f.next(true); pair=f.runtime.pairs["1:2"]; clock=f.runtime.clock
 f.dt=1; f.next(true)
 check(f.runtime.pairs["1:2"]==pair and not pair.latched and math.abs(f.runtime.clock-clock-0.25)<1e-7,"long frame clamps clock and releases unobserved contact without erasing pair")
 check(#f.damage==2,"long frame never settles stale velocity as a second hit")
 for _,dt in ipairs({0.12,0.2,0.25}) do
  f=fixture(); f.dt=dt; f.next(true); pair=f.runtime.pairs["1:2"]
  for i=1,12 do
   f.next(true)
   check(pair.latched and pair.seenFrame==f.frame,"fresh low-FPS contact survives lateUpdate tick: "..dt)
  end
  check(#f.damage==2,"continuous low-FPS contact damages each ship only once: "..dt)
  f.next(false)
  check(not pair.latched,"following low-FPS frame without contact releases latch: "..dt)
 end
 f=fixture(); f.dt=0.25; f.next(true); f.runtime.tick(1)
 check(f.runtime.pairs["1:2"].latched and #f.damage==2,"same-frame long tick keeps freshly observed contact latched")
 for _,collected in ipairs({14,15,16}) do
  f=fixture(); local rechecks,collects=0,0
  f.contacts={{actor=f.enemy,normal=v(-1),depth=1},{actor=f.enemy,normal=v(-1),depth=1},{actor=f.enemy,normal=v(-1),depth=1}}
  function f.adapter.nativeOverlap() collects=collects+1; return f.contacts,collected end
  function f.adapter.nativeRecheck(c) rechecks=rechecks+1; return c.normal,c.depth end
  f.next(false)
  check(f.runtime.statistics.nativeTests==16 and collected+rechecks==16,"collection and consume rechecks share total budget: "..collected)
  check(rechecks==16-collected and #f.places==1+rechecks,"budget exhaustion stops extra penetration and correction: "..collected)
  f.runtime.nativeUpdate(function(self) f.runtime.pushHulls(function() end,self,{},false) end,f.player.collision)
  check(collects==1 and f.runtime.statistics.nativeTests==16,"same-frame later native callback cannot restart exhausted budget: "..collected)
 end
 f=fixture(); f.enemy.hostile=false; f.contacts={{actor=f.enemy,normal=v(-1),depth=1}}
 f.next(false); check(#f.damage==0 and #f.places==0,"filtered actor receives neither damage nor custom separation")
 for _,flag in ipairs({"mode","scene","player","off","ready"}) do
  f=fixture()
  if flag=="mode" then f.mode="client" elseif flag=="scene" then f.scene="Station"
  elseif flag=="player" then f.player.allowed=false elseif flag=="off" then f.config.enabled=false else f.runtime.ready=false end
  f.next(true); check(#f.damage==0 and f.ramOriginal==1,"inactive runtime fallback: "..flag)
 end
 f=fixture(); f.runtime.tick(0.1)
 for i=1,200 do f.runtime.nativeUpdate(function() end,f.player.collision) end
 check(f.playerReads==1,"native contacts share one player lookup per frame")
 check(#f.damage==0,"many empty native callbacks do not invent collisions")
 f=fixture(); f.enemy.position=v(31); f.enemy.velocity=v(-200); f.player.velocity=v()
 f.smepMatch=true
 f.runtime.smep(function() f.enemy.position=v(21) end,f.enemy.object)
 check(#f.damage==2,"verified SMEP native correction settles both ships")
 f=fixture(); f.enemy.position=v(31); f.smepMatch=false
 f.runtime.smep(function() f.enemy.position=v(21) end,f.enemy.object)
 check(#f.damage==0,"unverified SMEP movement is never treated as contact")
 if mainSource then
  f=fixture(); local hooks,events,commands,removed={},{},{},{}
  local game={config={}}
  function game.readJson() return f.config end
  function game.patch(class,method,fn) hooks[class.."."..method]=fn; return class.."."..method end
  function game.off(handle) removed[#removed+1]=handle end
  function game.on(name,fn) events[name]=fn end
  function game.addCommand(name,fn) commands[name]=fn end
  function game.saveConfig() end
  function game.ship() return nil end
  function game.type() return {__new=v} end
  local savedGame=_G.game; _G.game=game
  local names={"lib.adapter","lib.native","lib.runtime","lib.geometry","lib.balance"}; local saved={}
  for _,name in ipairs(names) do saved[name]={package.loaded[name],package.preload[name]}; package.loaded[name]=nil end
  package.preload["lib.adapter"]=function() return {new=function() return f.adapter end} end
  package.preload["lib.native"]=function() return {attach=function(a) return a end} end
  package.preload["lib.runtime"]=function() return {new=function(...) f.mainRuntime=Runtime.new(...); return f.mainRuntime end} end
  package.preload["lib.geometry"]=function() return geometry end
  package.preload["lib.balance"]=function() return balance end
  local loaded,err=pcall(assert(load(mainSource,"@scripts/main.lua")))
  for _,name in ipairs(names) do package.loaded[name],package.preload[name]=saved[name][1],saved[name][2] end
  check(loaded,"real main initializes: "..tostring(err))
  check(hooks["GoF2Remake.World.NpcShip.Update"]==nil and hooks["GoF2Remake.Flight.ShipController.Update"]==nil,"no per-ship Update hooks")
  check(hooks["GoF2Remake.Flight.Obstacle.Touches"]==nil,"no global obstacle contact hook")
  local update=hooks["GoF2Remake.Flight.PlayerCollision.Update"]
  local hulls=hooks["GoF2Remake.Flight.PlayerCollision.PushOutOfHulls"]
  local solid=hooks["GoF2Remake.Flight.PlayerCollision.Solid"]
  local ram=hooks["GoF2Remake.Flight.PlayerCollision.Ram"]
  check(update and hulls and solid and ram,"bounded native pipeline hooks present")
  if events.lateUpdate then events.lateUpdate(0.1) end
  local nativeCalls=0
  update(function(self)
   nativeCalls=nativeCalls+1
   hulls(function()
    local yes=solid(function() return true end,self,{target=f.enemy.target})
    check(yes,"native solidity is never disabled")
    ram(function() error("matching enemy must not double damage") end,self,v(-1))
   end,self,{},false)
  end,f.player.collision)
  check(nativeCalls==1 and #f.damage==2,"real main uses original once and settles native contact")
  check(commands.gof2collision~=nil,"diagnostic command remains registered")
  commands.gof2collision("cap 0.25"); near(game.config.maxDamageFraction,0.25,"valid cap persists")
  commands.gof2collision("cap 0.75"); near(game.config.maxDamageFraction,0.25,"invalid cap rejected")
  _G.game=savedGame
 end
 return checks
end
return run
