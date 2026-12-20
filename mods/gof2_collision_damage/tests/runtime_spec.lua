-- Actual native-contact runtime and main, without Unity or save manipulation.
return function(Runtime,geometry,balance,mainSource)
 local checks=0
 local function check(ok,msg) checks=checks+1;assert(ok,msg) end
 local function near(a,b,msg) check(math.abs(a-b)<1e-7,msg) end
 local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
 local function fixture()
  local f={frame=1,dt=0.1,mode="none",scene="Space",damage={},events={},originals=0,prepares=0,restores=0,physics=0,match=true,logs={}}
  f.player={id=1,object={},collision={},target={},kind="player",alive=true,allowed=true,baseHull=1000,baseArmor=0,velocity=v(100)}
  f.enemy={id=2,object={},target={},spec={ship=42},kind="npc",alive=true,hostile=true,baseHull=1000,baseArmor=0,velocity=v()}
  local c={enabled=true,minSpeed=10,damageDivisor=500,exponent=1.5,damageMultiplier=1,ramDamageMultiplier=2,
   maxDamageFraction=0.5,minMass=0.5,maxMass=4,referenceSize=20,
   graceSeconds=0.5,releaseSeconds=0.12,teleportSpeedMps=3000,maxSweepMeters=300,separationSkinMeters=0.02,
   maxNativeTests=16,maxCandidates=4,massOverrides={},debug=false,refreshSeconds=0.25,contactSkinMeters=0.12}
  local A={}
  function A.frame() return f.frame end
  function A.dt() return f.dt end
  function A.active(config) return config.enabled and f.scene=="Space" and f.mode=="none" end
  function A.player() f.playerReads=(f.playerReads or 0)+1;return f.player end
  function A.position(a) return a.position or v() end
  function A.id(o) if o==f.player.collision or o==f.player.object then return 1 end;return o.id or tostring(o) end
  function A.playerAllowed(p) return p and p.allowed and p.alive end
  function A.npcAllowed(a) return a and a.alive and a.hostile and not a.wingman end
  function A.npc(o) return o==f.enemy.object and f.enemy or nil end
  function A.component(t,class) return t==f.enemy.target and class:find("NpcShip",1,true) and f.enemy.object or nil end
  function A.field(o,k,default) local value=type(o)=="table" and o[k] or nil;if value~=nil then return value end;return default end
  function A.nativePlayerVelocity() return f.player.velocity end
  function A.nativeReplayRam(original,self,normal,velocity)
   f.replayVelocity=velocity
   local ok,err=pcall(original,self,normal)
   f.replayVelocity=nil
   if not ok then error(err) end
  end
  function A.nativeVelocity(original,self) return f.replayVelocity or original(self) end
  function A.nativeNpcVelocity(a) return a.velocity or v() end
  function A.nativeMass(a) return a.mass or 1 end
  function A.baseHull(a) return a.baseHull end
  function A.baseArmor(a) return a.baseArmor end
  function A.collisionSnapshot(a)
   f.snapshotReads=(f.snapshotReads or 0)+1
   local result={}
   for key,value in pairs(a.pools or {}) do result[key]=value end
   return result
  end
  function A.nativePrepare() f.prepares=f.prepares+1;f.proxy=true;f.state={};if f.priority then f.priority.ready=true end;return f.state end
  function A.nativeRestore(state) if state then f.restores=f.restores+1;f.restoredState=state;f.proxy=false end end
  function A.nativeRamContact(_,_,_,_,budget,displacement)
   f.contactCalls=(f.contactCalls or 0)+1;f.lastContactDisplacement=displacement
   if budget<=0 then return nil,0 end;f.physics=f.physics+1;return f.match and f.enemy or nil,1
  end
  function A.nativeObstacleActor(o) return o.actor end
  function A.obstacleTarget(o) return o.target end
  function A.nativePriority(target,clock,ttl)
   if target~=f.enemy.target then return false,"invalid-target" end
   f.priority={target=target,expires=clock+ttl,ready=f.priority and f.priority.ready or false};return true
  end
  function A.nativePriorityReady(target,clock) return f.priority and f.priority.target==target and f.priority.expires>=clock and f.priority.ready or false end
  function A.nativeClearPriority(target) if f.priority and (target==nil or target==f.priority.target) then f.priority=nil end end
  function A.nativeRefinePending() return f.refinePending==true end
  function A.nativeRefinePriority(_,_,_,budget) f.refines=(f.refines or 0)+1;check(budget==f.config.maxNativeTests-f.runtime.statistics.nativeTests,"refine receives remaining shared native budget");if f.refineError then error("refine callback failure") end;return f.refineSuccess,2 end
  function A.call(_,method,arg) if method=="CheckHulls" then f.extraChecks=(f.extraChecks or 0)+1;f.runtime.checkHulls(function(object) f.ram(object) end,f.player.collision,arg) end end
  function A.nativeFinishRefine() f.finishes=(f.finishes or 0)+1 end
  function A.nativeReset() f.proxy=false;f.priority=nil end
  function A.nativeGrace(collision,seconds)
   f.graceCalls=(f.graceCalls or 0)+1;f.grace=math.max(f.grace or 0,seconds)
   collision.graceLeft=math.max(collision.graceLeft or 0,seconds)
  end
  function A.damage(a,amount,byNpc,normal)
   f.damage[#f.damage+1]={actor=a,amount=amount,byNpc=byNpc,normal=normal}
   if a.remaining then a.remaining=a.remaining-amount;if a.remaining<=0 then a.alive=false end end
   if f.onDamage then f.onDamage(a) end
   return a.report or true
  end
  function A.ramImpact(a,report) f.impacts=f.impacts or {};f.impacts[#f.impacts+1]={actor=a,report=report} end
  function A.emit(name,...)
   f.events[#f.events+1]={name=name,args=table.pack(...)}
  end
  function A.reset() f.resets=(f.resets or 0)+1 end
  function A.log(t) f.logs[#f.logs+1]=t end
  function A.notice(t) A.log(t) end
  function A.warn(_,t) A.log(t) end
  local r=Runtime.new(A,c,geometry,balance);r.ready=true;f.adapter,f.runtime,f.config=A,r,c
  function f.ram(self) return r.ram(function() f.ramOriginal=(f.ramOriginal or 0)+1 end,self,v(-1)) end
  function f.next(contact)
   f.frame=f.frame+1
   r.nativeUpdate(function(self)
    f.originals=f.originals+1
    self.graceLeft=math.max(0,(self.graceLeft or 0)-f.dt)
    for _,landmarks in ipairs({true,false}) do
     r.checkHulls(function(object,l) f.hullOriginals=(f.hullOriginals or 0)+1;if contact and not l then f.ram(object) end end,self,landmarks)
    end
   end,f.player.collision)
   r.tick(f.dt)
  end
  return f
 end
 local f=fixture();f.next(true)
 local dp,dn=balance.calculate(100,1,1,1000,1000,f.config)
 near(dp,31.622776601684,"native speed-loss curve with player tuning multiplier")
 near(dn,31.622776601684,"native speed-loss curve before shared combat multiplier")
 check(#f.damage==2,"native hull contact damages both ships")
 near(f.damage[1].amount,dn*2,"enemy receives shared ram multiplier");near(f.damage[2].amount,dp*2,"player receives the same ram multiplier")
 check(#f.events==1 and f.events[1].name=="gof2_collision_damage:manual_hit_v1","manual contact emits one scalar diagnostic event")
 local event=f.events[1].args
 near(event[1],100,"diagnostic captures the contact normal speed")
 near(event[6],50,"diagnostic includes player velocity loss")
 near(event[7],50,"diagnostic includes enemy velocity loss")
 near(event[11],1,"manual diagnostic reports the new base multiplier")
 near(event[13],2,"manual diagnostic retains the common final multiplier")
 near(event[14],dn*2,"diagnostic formula request matches the damage call")
 near(event[16],dn*2,"diagnostic reports the player submitted amount")
 near(event[17],dn*2,"diagnostic reports the enemy submitted amount")
 check(event.n==38,"extended diagnostic event preserves 24 fields and appends two seven-value configurations")
 near(event[31],100,"player flight speed is included separately from normal closing speed")
 near(event[38],0,"stationary enemy flight speed is reported as zero")
 -- Same measured closure for a manual or guided contact. Ship weights
 -- are a controlled input, not inferred from the HP in the screenshot.
 for _,guided in ipairs({false,true}) do
  local case=fixture()
  case.player.velocity=v(360,12);case.enemy.velocity=v(28,65)
  case.player.baseHull=327;case.player.baseArmor=160;case.enemy.baseHull=520
  case.player.pools={shield=123,maxShield=280,armor=44,maxArmor=160,hull=327,maxHull=327}
  case.enemy.pools={shield=0,maxShield=0,armor=0,maxArmor=0,hull=520,maxHull=520}
  case.runtime.setGuidedContactClassifier(function() return guided end)
  case.next(true);case.next(true)
  check(#case.damage==2 and case.graceCalls==1,"one settlement for the 332 m/s contact")
  near(case.damage[1].amount,198.94840644951,"target request at 332 m/s")
  near(case.damage[2].amount,186.32283450175,"pilot request at 332 m/s excluding shield")
  check(#case.events==(guided and 0 or 1),"only the manual version sends a diagnostic")
 end
 f=fixture();f.player.velocity=v(10);f.player.baseHull=487;f.enemy.baseHull=520
 f.next(true)
 check(#f.damage==1 and f.damage[1].actor==f.enemy,"a sub-point request is suppressed independently per ship")
 near(f.events[1].args[14],.974,"formula request survives the submission floor")
 near(f.events[1].args[16],0,"player request below one point never reaches native damage")
 near(f.events[1].args[17],1.04,"enemy request above one point reaches native damage")
 f=fixture();f.player.velocity=v(30,40);f.enemy.velocity=v(0,0,12)
 f.player.pools={shield=40,maxShield=100,armor=80,maxArmor=200,hull=300,maxHull=400}
 f.enemy.pools={shield=50,maxShield=150,armor=90,maxArmor=250,hull=350,maxHull=500}
 f.onDamage=function()
  f.player.pools.shield=0;f.enemy.pools.armor=0
 end
 f.next(true)
 local snapshotEvent=f.events[1].args
 check(snapshotEvent[25]==40 and snapshotEvent[26]==100 and snapshotEvent[27]==80
  and snapshotEvent[28]==200 and snapshotEvent[29]==300 and snapshotEvent[30]==400,
  "all player configuration fields capture the original pre-damage values")
 check(snapshotEvent[32]==50 and snapshotEvent[33]==150 and snapshotEvent[34]==90
  and snapshotEvent[35]==250 and snapshotEvent[36]==350 and snapshotEvent[37]==500,
  "enemy configuration is captured before even the first damage callback")
 near(snapshotEvent[31],50,"player flight speed uses the full velocity vector magnitude in m/s")
 near(snapshotEvent[38],12,"enemy flight speed is not converted a second time")
 check(f.snapshotReads==2,"one configuration snapshot per side is sufficient")
 -- Reproduce the HUD report with live maxima, a stationary player and an
 -- oblique enemy approach. Exercise the real adapter and balance together.
 do
  local bridge=require("lib.adapter").new({})
  local function scene()
   local case=fixture()
   case.adapter.baseHull=bridge.baseHull
   case.adapter.baseArmor=bridge.baseArmor
   case.adapter.collisionSnapshot=bridge.collisionSnapshot
   case.player.mass=1.97;case.enemy.mass=2.91
   case.player.velocity=v();case.enemy.velocity=v(-49.3,math.sqrt(100^2-49.3^2))
   case.player.target.hitpoints={shield=264,maxShield=280,armor=160,maxArmor=160,hull=327,maxHull=327}
   case.player.health={Hp=case.player.target.hitpoints}
   case.enemy.target.hitpoints={shield=0,maxShield=0,armor=0,maxArmor=0,hull=462,maxHull=520}
   return case
  end
  local case=scene()
  case.next(true)
  local data=case.events[1].args
  check(data[4]==487 and data[4]==data[28]+data[30],"player H includes 327 upgraded hull and 160 armor")
  check(data[5]==520 and data[5]==data[35]+data[37],"enemy H uses maximum hull despite earlier damage")
  near(data[1],49.3,"only the closing component contributes on an oblique contact")
  near(data[31],0,"a genuine zero speed is preserved")
  near(data[38],100,"full enemy speed is distinct from its closing component")
  near(case.damage[2].amount,13.886221222803212,"player submission uses live maxima")
  near(case.damage[1].amount,8.258826030736134,"enemy submission uses the new multiplier")
  case=scene()
  case.runtime.setGuidedContactClassifier(function() return true end)
  case.next(true)
  check(#case.events==0,"guided contact does not enter the manual diagnostic HUD")
  near(case.damage[2].amount,13.886221222803212,"guided and manual collisions use the same live maxima")
  case=scene()
  case.adapter.collisionSnapshot=function() error("snapshot failed") end
  case.next(true)
  near(case.damage[2].amount,13.886221222803212,"fallback uses live maxima after a diagnostic failure")
  check(case.events[1].args[30]==-1,"failed snapshot remains explicitly unavailable")
  case=scene()
  case.adapter.nativePlayerVelocity=function() return v(),false end
  case.adapter.nativeNpcVelocity=function() return v(),false end
  case.next(true)
  check(case.events[1].args[31]==-1 and case.events[1].args[38]==-1,
   "unreadable flight speeds never masquerade as stationary ships")
 end
 f=fixture();f.next(true)
 check(f.damage[1].actor==f.enemy and not f.damage[1].byNpc,"player ram keeps kill attribution")
 check(f.damage[2].actor==f.player and f.damage[2].byNpc,"player harm uses NPC attribution")
 check((f.ramOriginal or 0)==0,"enemy contact never doubles native player damage")
 check(f.originals==1 and f.hullOriginals==2,"native frame and both hull passes run once")
 check(f.prepares==1 and f.restores==1 and f.restoredState==f.state and not f.proxy,"owned temporary state restored after frame")
 check(f.graceCalls==1 and f.grace==f.config.graceSeconds,"successful hit synchronizes native protection once")
 check(f.runtime.nativeContext==nil and f.runtime.path==nil and f.runtime.target==nil,"all contact scopes cleared after frame")
 local regular=f
 f=fixture();f.runtime.nativeUpdate(function(self)
  f.runtime.checkHulls(function(object)
   f.player.position=v(-0.8,0,0);f.ram(object)
  end,self,false)
 end,f.player.collision)
 check(f.lastContactDisplacement and math.abs(f.lastContactDisplacement.x+0.8)<1e-9,
  "native hull association receives the actual PushOut displacement after contact")
 f=fixture();f.player.velocity=v(1000);f.next(true)
 near(f.damage[1].amount,1000,"enemy damage caps at its own full maximum durability")
 near(f.damage[2].amount,1000,"player damage uses the same coefficient and own full durability cap")
 f=regular
 f.next(true);check(#f.damage==2,"continuous native contact stays latched")
 check(f.graceCalls==1,"continuous contact does not reset native grace every frame")
 for i=1,6 do f.next(false) end;f.next(true);check(#f.damage==4,"separated contact after grace can hit again")
 f=fixture();f.player.velocity=v();f.enemy.velocity=v(-200);f.enemy.remaining=10;f.next(true)
 check(#f.damage==2 and f.damage[1].byNpc and not f.enemy.alive,"enemy self ram has no false player kill credit")
 for _,flag in ipairs({"hostile","wingman"}) do
  f=fixture();if flag=="hostile" then f.enemy.hostile=false else f.enemy.wingman=true end
  f.next(true);check(#f.damage==0 and f.ramOriginal==1,"friendly contact keeps native behavior: "..flag)
 end
 f=fixture();f.match=false;f.next(true);check(#f.damage==0 and f.ramOriginal==1,"unmatched environment uses native Ram")
 f=fixture();f.runtime.nativeUpdate(function(self)
  local result=f.runtime.volume(function(_,p) f.volumeOriginal=(f.volumeOriginal or 0)+1;return p end,{actor=f.enemy},v(4))
  check(result.x==4,"volume preserves original return");f.ram(self)
  f.ram(self)
 end,f.player.collision)
 check(f.volumeOriginal==1 and #f.damage==2,"actual native volume identifies enemy")
 check(f.physics==0,"identified volume contact needs no extra Physics test")
 check(f.ramOriginal==1,"volume's consumed actor never leaks to an unrelated environment Ram")
 f=fixture();f.runtime.nativeUpdate(function(self) f.runtime.volume(function(_,p) return p end,{},v());f.ram(self) end,f.player.collision)
 check(#f.damage==0 and f.ramOriginal==1,"scenery volume retains native damage")
 -- First slice fails association, later slice identifies the same actual
 -- enemy contact. Native damage must not land before the mod's player loss.
 for _,order in ipairs({"unmatched-first","matched-first"}) do
  f=fixture();local nativeLoss=0
  f.runtime.nativeUpdate(function(self)
   f.runtime.checkHulls(function(object)
    for i=1,2 do
     f.match=(order=="unmatched-first" and i==2) or (order=="matched-first" and i==1)
     f.runtime.ram(function()
      if (f.grace or 0)<=0 then nativeLoss=nativeLoss+700;f.grace=0.5 end
     end,object,v(-1))
    end
   end,self,false)
  end,f.player.collision)
  check(nativeLoss==0 and #f.damage==2,"unclassified and classified contacts cannot double player damage: "..order)
  near(f.damage[1].amount,63.245553203368,"enemy receives shared multiplier after its own native curve: "..order)
  near(f.damage[2].amount,63.245553203368,"player receives shared multiplier after its own native curve: "..order)
 end
 f=fixture();local nativeOrder={}
 f.match=false
 f.runtime.nativeUpdate(function(self)
  f.runtime.checkHulls(function(object)
   for _,normal in ipairs({v(1),v(-1)}) do
    f.runtime.ram(function(_,n)
     nativeOrder[#nativeOrder+1]=n.x
     near(f.replayVelocity.x,100,"environment replay retains the original contact velocity")
    end,object,normal)
    check(#nativeOrder==0,"unidentified hull damage waits until classification finishes")
   end
   f.player.velocity=v(500)
  end,self,false)
 end,f.player.collision)
 check(#nativeOrder==2 and nativeOrder[1]==1 and nativeOrder[2]==-1,"environment-only native fallbacks preserve order and normals")
 f=fixture();f.enemy.baseHull=200;f.next(true)
 near(f.damage[1].amount,12.649110640674,"enemy multiplier applies after its own 200-point durability baseline")
 near(f.damage[2].amount,63.245553203368,"player damage uses shared multiplier and its own durability baseline")
 f=fixture();f.player.baseArmor=500;f.enemy.baseArmor=100;f.next(true)
 near(f.damage[1].amount,69.570108523704,"NPC maximum armor contributes to its damage durability baseline")
 near(f.damage[2].amount,94.868329805052,"player maximum armor contributes to its damage durability baseline")
 f=fixture();f.player.collision.graceLeft=0.3;f.next(true)
 check(#f.damage==1 and f.damage[1].actor==f.enemy,"recent native collision grace blocks extra mod player damage while enemy still takes its hit")
 f=fixture();f.runtime.nativeUpdate(function(self)
  f.runtime.checkHulls(function(object)
   f.ram(object)
   f.enemy.id=3
   f.ram(object)
  end,self,false)
 end,f.player.collision)
 check(#f.damage==3 and f.damage[1].actor==f.enemy and f.damage[2].actor==f.player and f.damage[3].actor==f.enemy,
  "two distinct enemy pairs cannot charge the player twice inside native collision grace")
 f=fixture();local nativeLoss=0
 f.runtime.nativeUpdate(function(self)
  f.runtime.ram(function(collision)
   nativeLoss=nativeLoss+700;collision.graceLeft=0.5
  end,self,v(-1))
  f.runtime.checkHulls(function(object) f.ram(object) end,self,false)
 end,f.player.collision)
 check(nativeLoss==700 and #f.damage==1 and f.damage[1].actor==f.enemy,"an earlier environment collision protects the player from a second mod request in that frame")
 f=fixture();f.player.report={total=20,shield=5,armor=10,hull=5};f.enemy.report={total=100,shield=0,armor=0,hull=100}
 local playerReport,enemyReport
 f.runtime.onHit(function(_,_,_,_,_,p,e) playerReport,enemyReport=p,e end)
 f.next(true)
 check(playerReport==f.player.report and enemyReport==f.enemy.report,"runtime forwards measured losses after both native damage calls")
 check(f.events[1].args[19]==5 and f.events[1].args[20]==10 and f.events[1].args[21]==5,
  "diagnostic event reports measured player shield, armor and hull losses")
 check(f.events[1].args[22]==0 and f.events[1].args[24]==100,
  "diagnostic event reports measured enemy shield and hull losses")
 f=fixture();f.player.velocity=v(5);f.next(true)
 check(#f.damage==0 and #f.events==1,"recognized low-speed contact is visible even when formula damage is zero")
 near(f.events[1].args[1],5,"zero-damage event still contains the measured contact speed")
 near(f.events[1].args[16],0,"sub-point damage is reported as no submitted request")
 for i=1,10 do f.next(true) end
 check(#f.damage==0 and #f.events==1,"a continuous brush does not flood the diagnostic overlay")
 f.player.velocity=v(180);f.next(true)
 check(#f.damage==2 and #f.events==2,"a low-speed brush leaves the next damaging contact eligible")
 for i=1,12 do f.next(true) end
 check(#f.damage==2 and f.graceCalls==1,"a settled impact still latches while the ships remain touching")
 f=fixture()
 f.runtime.nativeUpdate(function(self)
  f.runtime.checkHulls(function(object)
   f.runtime.ram(function() error("wing fell through") end,object,v(0,-1))
   f.ram(object)
   f.ram(object)
  end,self,false)
 end,f.player.collision)
 check(#f.damage==2 and f.graceCalls==1 and #f.events==2,"wing graze and nose strike in a single frame settle once")
 near(f.events[2].args[1],100,"the closing normal is used instead of the first tangential normal")
 f=fixture();local fxCalls=0
 f.enemy.report={total=90,shield=30,armor=40,hull=20}
 f.runtime.feedback={impact=function(a,e,p,pr,speed,n)
  fxCalls=fxCalls+1
  check(#f.damage==2 and e==f.enemy.report and p==f.player,"feedback runs after both damage calls")
  check(speed==100 and n.x==1,"one impact receives the measured speed and contact direction")
  return true
 end}
 f.next(true);f.next(true)
 check(fxCalls==1 and not f.impacts and #f.damage==2,"custom impact plays once without stock duplication")
 f=fixture();f.enemy.report={total=60,shield=60,armor=0,hull=0}
 f.runtime.feedback={impact=function() error("optional audio unavailable") end}
 f.next(true)
 check(#f.damage==2 and #f.impacts==1 and #f.events==1 and f.restores==1,"optional FX failure cannot interrupt settlement, restoration or HUD")
 f=fixture();f.runtime.setGuidedContactClassifier(function() return true end);f.next(true)
 check(#f.events==0,"guided equipment contact is excluded from manual-only diagnostics")
 f=fixture();f.enemy.report={total=90,shield=30,armor=40,hull=20};f.next(true)
 check(#f.impacts==1 and f.impacts[1].actor==f.enemy and f.impacts[1].report==f.enemy.report,
  "enemy spatial impact feedback follows a measured native shield/armor/hull loss")
 f=fixture();f.player.velocity=v(10000);f.next(true)
 check(#f.damage==0 and f.runtime.statistics.teleports==1 and f.restores==1,"extreme velocity filters damage and restores state")
 f=fixture();f.onDamage=function() f.runtime.reset(true) end;f.next(true)
 check(#f.damage==1 and not f.proxy,"synchronous scene change aborts second ship damage")
 check(f.runtime.nativeContext==nil and f.runtime.path==nil,"scene change cannot retain contact context")
 f=fixture();f.player.remaining=10;f.onDamage=function(a) if a==f.player and not a.alive then f.runtime.reset(true) end end;f.next(true)
 check(#f.damage==2 and not f.proxy,"player death restores temporary state")
 f=fixture();local calls=0
 local ok=pcall(f.runtime.nativeUpdate,function() calls=calls+1;error("native failure") end,f.player.collision)
 check(not ok and calls==1,"original failure is not rerun")
 check(not f.proxy and f.restores==1 and f.runtime.nativeContext==nil,"original failure restores state and scope")
 f=fixture();ok=pcall(f.runtime.nativeUpdate,function(self) f.runtime.checkHulls(function() error("hull failure") end,self,false) end,f.player.collision)
 check(not ok and f.runtime.path==nil and f.runtime.target==nil and not f.proxy,"nested hull failure restores both scopes")
 for _,dt in ipairs({0,0.5}) do f=fixture();f.dt=dt;f.next(true);check(#f.damage==0 and f.ramOriginal==1 and f.prepares==0,"paused/long frame makes no mod preparation") end
 f=fixture();f.next(true);local pair=f.runtime.pairs["1:2"];local clock=f.runtime.clock
 f.dt=0;for i=1,10 do f.next(true) end
 check(f.runtime.clock==clock and f.runtime.pairs["1:2"]==pair and pair.latched,"pause freezes clock, grace and latch")
 f.dt=0.1;f.next(true);check(#f.damage==2,"resume cannot repeat persistent-contact damage")
 f=fixture();f.next(true);clock=f.runtime.clock;f.dt=1;f.next(true)
 near(f.runtime.clock-clock,0.25,"stalled lateUpdate clock is bounded");check(#f.damage==2,"long frame never repeats stale damage")
 for _,dt in ipairs({0.12,0.2,0.25}) do
  f=fixture();f.dt=dt;f.next(true);pair=f.runtime.pairs["1:2"]
  for i=1,12 do f.next(true);check(pair.latched and pair.seenFrame==f.frame,"low-FPS fresh contact stays latched: "..dt) end
  check(#f.damage==2,"continuous low-FPS contact damages only once: "..dt)
  f.next(false);check(not pair.latched,"no-contact low-FPS frame releases latch: "..dt)
 end
 f=fixture();f.config.maxNativeTests=2
 f.runtime.nativeUpdate(function(self) f.runtime.checkHulls(function(object) for i=1,4 do f.ram(object) end end,self,false) end,f.player.collision)
 check(f.physics<=2 and f.runtime.statistics.nativeTests<=2,"actual-contact Physics calls share one frame budget")
 check(#f.damage==2,"budget-limited repeated Ram cannot multiply damage")
 check(f.graceCalls==1 and f.grace==f.config.graceSeconds,"native grace prevents later unclassified Ram from doubling a settled hit")
 f=fixture();f.runtime.nativeUpdate(function(self)
  f.runtime.nativeUpdate(function(object) f.runtime.checkHulls(function(inner) f.ram(inner) end,object,false) end,self)
 end,f.player.collision)
 check(f.prepares==1 and f.restores==1 and #f.damage==2,"reentrant native Update keeps the outer owned scope")
 f=fixture();f.onDamage=function() error("damage callback failure") end
 ok=pcall(f.runtime.nativeUpdate,function(self) f.runtime.checkHulls(function(object) f.ram(object) end,self,false) end,f.player.collision)
 check(not ok and #f.damage==1 and f.graceCalls==1 and f.grace>0,"native grace is set before a throwing damage callback")
 check(f.restores==1 and not f.proxy and f.runtime.nativeContext==nil,"throwing damage callback restores native frame state")
 for _,flag in ipairs({"mode","scene","player","off","ready"}) do
  f=fixture()
  if flag=="mode" then f.mode="client" elseif flag=="scene" then f.scene="Station" elseif flag=="player" then f.player.allowed=false
  elseif flag=="off" then f.config.enabled=false else f.runtime.ready=false end
  f.next(true);check(#f.damage==0 and f.ramOriginal==1 and f.prepares==0,"inactive runtime passes native unchanged: "..flag)
 end
 f=fixture();for i=1,100 do f.next(false) end
 check(f.originals==100 and f.hullOriginals==200 and f.prepares==100 and f.restores==100,"empty frames only enter frame and hull scopes")
 check(f.physics==0 and (f.contactCalls or 0)==0 and #f.damage==0,"empty Exact frames never scan buffers, add Physics or invent damage")
 check((f.snapshotReads or 0)==0,"empty flight frames do not read diagnostic health configurations")
 check(f.refines==nil,"ordinary Exact frames never enter equipment refinement")
 f=fixture();local accepted=f.runtime.priority(f.enemy.target,0.5)
 check(accepted and not f.runtime.priorityReady(f.enemy.target),"priority skill waits for native preparation")
 f.next(false);check(f.runtime.priorityReady(f.enemy.target),"skill priority becomes ready after native scope")
 local generation=f.runtime.generation
 f.runtime.nativeUpdate(function()
  f.runtime.clearPriority(f.enemy.target)
  check(f.proxy and f.runtime.generation==generation,"clearing priority cannot reset an active native frame")
 end,f.player.collision)
 check(not f.proxy and not f.runtime.priorityReady(f.enemy.target),"cleared lease is reflected after native restoration")
 for _,flag in ipairs({"paused","scene","player","ready"}) do
  f=fixture();if flag=="paused" then f.dt=0 elseif flag=="scene" then f.scene="Station" elseif flag=="player" then f.player.allowed=false else f.runtime.ready=false end
  check(not f.runtime.priority(f.enemy.target,1) and not f.runtime.priorityReady(f.enemy.target),"inactive skill backend refuses priority: "..flag)
 end
 f=fixture();local notifications=0
 local unsubscribe=f.runtime.onHit(function(target,speed,playerRaw,npcRaw,id,pr,er,n,velocity,loss)
  notifications=notifications+1
  check(target==f.enemy.target and #f.damage==2,"hit subscriber runs only after both damage submissions")
  near(speed,100,"subscriber receives native relative speed");near(playerRaw,dp*2,"subscriber receives final player request");near(npcRaw,dn*2,"subscriber receives final NPC request")
  check(n.x==1 and n.y==0 and n.z==0,"response normal points from player toward enemy")
  check(velocity.x==100 and velocity.y==0 and loss==50,"recoil receives the same pilot velocity and mass loss as the damage formula")
  local prior=f.runtime.generation;f.runtime.clearPriority(target);check(f.runtime.generation==prior,"subscriber lease clear never changes generation")
 end)
 f.runtime.priority(f.enemy.target,1);f.next(true);check(notifications==1 and not f.proxy and #f.logs==0,"equipment hit callback completes without a swallowed assertion")
 unsubscribe();for i=1,6 do f.next(false) end;f.next(true);check(notifications==1 and #f.damage==4,"hit subscription can be removed without changing collision damage")
 f=fixture();f.adapter.nativePlayerVelocity=function() return v(),false end;f.enemy.velocity=v(-60)
 local missing=false
 f.runtime.onHit(function(_,speed,dp0,dn0,id,pr,er,n,velocity,loss)
  missing=velocity==nil and speed==60 and loss==30
 end)
 f.next(true)
 check(missing,"missing player velocity cannot trigger artificial recoil on enemy-initiated contact")
 f=fixture();notifications=0;f.runtime.onHit(function() notifications=notifications+1 end)
 f.onDamage=function() f.runtime.reset(true) end;f.next(true)
 check(notifications==0 and #f.damage==1,"scene/epoch change before bilateral completion never notifies equipment")
 f=fixture();f.runtime.onHit(function() error("subscriber failure") end);f.next(true)
 check(#f.damage==2 and (f.ramOriginal or 0)==0 and #f.logs>0,"subscriber exception cannot rerun damage or native Ram")
 f=fixture();f.refinePending=true;f.refineSuccess=true;f.next(false)
 check(f.refines==1 and f.extraChecks==1 and f.finishes==1,"actual skill refinement reruns only native narrow phase")
 check(#f.damage==2 and f.runtime.statistics.nativeTests==3 and f.runtime.statistics.skillTests==2,"skill casts and real Ram share one native query budget")
 f=fixture();f.refinePending=true;f.refineSuccess=true;f.next(true)
 check(f.refines==nil and #f.damage==2,"existing actual native Ram suppresses skill refinement")
 f=fixture();f.refinePending=true;f.refineSuccess=true;f.runtime.nativeUpdate(function(self) f.ram(self) end,f.player.collision)
 check(f.refines==nil and f.ramOriginal==1,"unclassified environment Ram also suppresses skill refinement")
 f=fixture();f.refinePending=true;f.refineError=true
 ok=pcall(f.next,false);check(not ok and not f.proxy and f.restores==1,"skill refinement failure still restores native scope")
 if mainSource then
  f=fixture();local hooks,events,commands,signatures={},{},{},{};local game={config={}}
  function game.readJson() return f.config end
  function game.patch(class,method,fn,signature) hooks[class.."."..method]=fn;signatures[class.."."..method]=signature;return class.."."..method end
  function game.off() end
  function game.on(name,fn) events[name]=fn end
  function game.addCommand(name,fn) commands[name]=fn end
  function game.saveConfig() end
  function game.ship() return nil end
  function game.type() return {__new=v} end
  local savedGame=_G.game;_G.game=game
  local names={"lib.adapter","lib.native","lib.runtime","lib.geometry","lib.balance","lib.ram_equipment"};local saved={}
  for _,name in ipairs(names) do saved[name]={package.loaded[name],package.preload[name]};package.loaded[name]=nil end
  package.preload["lib.adapter"]=function() return {new=function() return f.adapter end} end
  package.preload["lib.native"]=function() return {attach=function(a) return a end} end
  package.preload["lib.runtime"]=function() return {new=function(...) f.mainRuntime=Runtime.new(...);return f.mainRuntime end} end
  package.preload["lib.ram_equipment"]=function() return {new=function(_,a,r)
   check(a==f.adapter and r==f.mainRuntime,"main shares its native adapter/runtime with equipment")
   local e={ready=true}
   function e.promote(devices) f.promotedDevices=devices end
   function e.turnScale(original,model) return original(model) end
   function e.tick() f.equipmentTicks=(f.equipmentTicks or 0)+1 end
   function e.reset() end;function e.database() end;function e.status() return {phase="idle",errors=0} end
   for _,name in ipairs({"canFire","fire","ending","use"}) do e[name]=function(original,...) return original(...) end end
   return e
  end} end
  package.preload["lib.geometry"]=function() return geometry end;package.preload["lib.balance"]=function() return balance end
  local loaded,err=pcall(assert(load(mainSource,"@scripts/main.lua")))
  for _,name in ipairs(names) do package.loaded[name],package.preload[name]=saved[name][1],saved[name][2] end
  check(loaded,"actual main initializes: "..tostring(err))
  check(f.mainRuntime.config.damageMultiplier==1 and f.mainRuntime.config.ramDamageMultiplier==2,
   "main uses rebalanced defaults without a saved override")
  local preloadCalls=0
  local fx=f.mainRuntime.feedback
  local preload=fx.preload
  fx.preload=function() preloadCalls=preloadCalls+1 end
  events.station();events.scene();events.space()
  check(preloadCalls==1,"only entering space initiates the bank preload")
  f.mode="client";events.space();f.mode="none"
  check(preloadCalls==1,"multiplayer never initiates the bank preload")
  local active=f.mainRuntime.active
  f.mainRuntime.active=function() error("not yet in flight") end
  check(pcall(events.space) and f.mainRuntime.ready,"preload errors cannot block flight startup")
  fx.preload=preload;f.mainRuntime.active=active
  local count=0;for _ in pairs(hooks) do count=count+1 end;check(count==10,"four collision and six equipment patches installed")
  for _,name in ipairs({"Attach","CanFire","Fire","End","Use"}) do check(hooks["GoF2Remake.Flight.PlayerDevices."..name]~=nil,"native equipment method is present: "..name) end
  check(signatures["GoF2Remake.Flight.PlayerDevices.Use"]=="int, bool","equipment Use overload is explicit")
  check(signatures["GoF2Remake.Flight.PlayerDevices.Attach"]=="GameObject, Database, Target, WeaponSystem",
   "device ordering targets the native Attach signature")
  check(hooks["GoF2Remake.Flight.FlightModel.get_TurnScale"]~=nil,
   "temporary guidance turn boost patches the native flight turn scale")
  check(hooks["GoF2Remake.Flight.PlayerCollision.Velocity"]==nil,
   "velocity replay adds no persistent getter patch on ordinary empty frames")
  local attached={}
  local result=hooks["GoF2Remake.Flight.PlayerDevices.Attach"](function() return attached end)
  check(result==attached and f.promotedDevices==attached,"native attach promotes entries after construction")
  for _,name in ipairs({"GoF2Remake.World.NpcShip.Update","GoF2Remake.Flight.ShipController.Update","GoF2Remake.Flight.PlayerCollision.Solid",
   "GoF2Remake.Flight.PlayerCollision.PushOutOfHulls","GoF2Remake.Flight.PlayerCollision.SweepHulls","GoF2Remake.World.NpcShip.SeparateSmepNpcFromPlayer",
   "GoF2Remake.Flight.Obstacle.Touches"}) do check(hooks[name]==nil,"hot patch removed: "..name) end
  local update=hooks["GoF2Remake.Flight.PlayerCollision.Update"];local hulls=hooks["GoF2Remake.Flight.PlayerCollision.CheckHulls"]
  local volume=hooks["GoF2Remake.Flight.Obstacle.PushOut"];local ram=hooks["GoF2Remake.Flight.PlayerCollision.Ram"]
  check(update and hulls and volume and ram,"required frame and actual-contact patches present")
  local patchCalls=0
  for frame=1,100 do
   f.frame=frame;patchCalls=patchCalls+1;update(function(self)
    for _,landmarks in ipairs({true,false}) do patchCalls=patchCalls+1;hulls(function()
     for shape=1,8 do for collider=1,32 do local nativeSolid=true end end
    end,self,landmarks) end
   end,f.player.collision);events.update(f.dt);events.lateUpdate(f.dt)
  end
  check(patchCalls==300 and f.physics==0 and #f.damage==0,"100 empty Exact frames have 300 patch entries despite dense native inner loops")
  check(f.equipmentTicks==100,"main runs equipment update without adding per-NPC collision entries")
  f.frame=101;update(function(self) hulls(function(object) ram(function() error("cannot double damage") end,object,v(-1)) end,self,false) end,f.player.collision)
  check(#f.damage==2,"actual main settles native enemy contact")
  check(commands.gof2collision~=nil,"diagnostics remain registered")
  commands.gof2collision("cap 0.25");near(game.config.maxDamageFraction,0.25,"valid cap persists")
  commands.gof2collision("cap 0.75");near(game.config.maxDamageFraction,0.25,"invalid cap is rejected")
  game.config.damageMultiplier=4;commands.gof2collision("on")
  near(f.mainRuntime.config.damageMultiplier,4,"explicit custom tuning remains supported")
  commands.gof2collision("reset")
  near(f.mainRuntime.config.damageMultiplier,1,"reset restores the new base multiplier")
  near(f.mainRuntime.config.ramDamageMultiplier,2,"reset preserves the shared final multiplier")
  f.mainRuntime.reset(true);f.mainRuntime.ready=true;f.frame=102;f.grace=0;f.damage={};f.graceCalls=0
  f.onDamage=function() error("synchronous damage handler failure") end
  local nativeRamCalls,nativePlayerDamage=0,0
  local succeeded=pcall(update,function(self)
   hulls(function(object) ram(function()
    nativeRamCalls=nativeRamCalls+1;if (f.grace or 0)<=0 then nativePlayerDamage=nativePlayerDamage+1 end
   end,object,v(-1)) end,self,false)
  end,f.player.collision)
  check(succeeded and nativeRamCalls==1 and nativePlayerDamage==0,"actual main's native fallback honors pre-set grace after damage handler throws")
  check(#f.damage==1 and not f.proxy and f.mainRuntime.ready==false,"failed callback disables mod safely after one damage submission")
  _G.game=savedGame
 end
 return checks
end
