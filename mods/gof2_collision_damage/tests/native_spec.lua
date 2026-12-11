-- Actual native helper against a CLR-shaped API mock (no Unity launch).
return function(Native)
 local checks=0
 local function check(ok,message) checks=checks+1; assert(ok,message) end
 local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
 local function fixture()
  local f={frame=1,dt=0.1,physics=0,reads={},calls={},warnings={},hulls=0,components=0,
   adds=0,destroys=0,sharedClears=0,ownedClears=0,nearCalls=0,gets=0,actorList={},overlaps={},hits={},mode=0}
  local transform={position=v(),rotation={},lossyScale=v(1,1,1),forward=v(1)}
  f.player={id=1,kind="player",transform=transform,position=v(),object={},visualModel={}}
  f.shape={enabled=true,center=v(),size=v(2,2,2),transform=transform}
  f.collision={id=100,SmepShapeCount=1,shapes={f.shape},probe={enabled=true,radius=0.1,transform=transform}}
  f.shared={Count=7,shared=true}; f.owned={Count=0,owned=true}
  f.config={referenceSize=20,minMass=0.5,maxMass=4,maxCandidates=8,maxSweepMeters=300,separationSkinMeters=0.02}
  local A={}
  function f.actor(id,x)
   local target={id=id+1000,isShip=true,hostileToPlayer=true}
   local t={position=v(x or 3),rotation={},lossyScale=v(1,1,1),forward=v(1)}
   local npc={id=id+2000,modelGo={transform={id=id+3000,name="model"..id,lossyScale=v(1,1,1)}},speed=1}
   local actor={id=id,kind="npc",target=target,object=npc,transform=t,position=t.position,spec={ship=id},allowed=true}
   npc.actor=actor; target.npc=npc
   local collider={id=id+4000,transform=t,body={target=target},shown=true}
   actor.collider=collider; target.hull={colliders={collider}}; f.actorList[#f.actorList+1]=target
   return actor,collider
  end
  function A.field(o,k,default)
   if type(o)=="string" then
    f.reads[o..":"..k]=(f.reads[o..":"..k] or 0)+1
    if o=="GoF2Remake.Flight.PlayerCollision" and k=="overlaps" then return f.overlaps end
    if o=="GoF2Remake.Flight.HullCollision" then if k=="hits" then return f.hits elseif k=="Any" then return true elseif k=="Mode" then return f.mode end end
    return default
   end
   local value; if type(o)=="table" then value=o[k] end; if value~=nil then return value end; return default
  end
  function A.id(o) return o.id or tostring(o) end
  function A.frame() return f.frame end
  function A.dt() return f.dt end
  function A.position(a) return a.position end
  function A.place(a,p) a.position=p; a.transform.position=p; f.placed=p end
  function A.npc(o) return o.actor end
  function A.npcAllowed(a) return a and a.allowed end
  function A.list(o) return o or {} end
  function A.warn(code,message) f.warnings[#f.warnings+1]={code,message} end
  function A.call(o,m,...)
   local p=table.pack(...); f.calls[m]=(f.calls[m] or 0)+1
   if m=="SmepShapeAt" then return o.shapes[p[1]+1] end
   if m=="Velocity" then return f.velocity or v(10) end
   if m=="TransformPoint" then local q=p[1]; local t=o.position or v(); return v(q.x+t.x,q.y+t.y,q.z+t.z) end
   if m=="InverseTransformPoint" then local q=p[1]; local t=o.position or v(); return v(q.x-t.x,q.y-t.y,q.z-t.z) end
   if m=="InverseTransformDirection" then return p[1] end
   if m=="BodyOf" then return p[1].body end
   if m=="Shown" then return p[1].shown end
   if m=="HullBounds" then f.hulls=f.hulls+1; return {center=v(),extents=v(1,2,3)} end
   if m=="ComputePenetration" then
    f.physics=f.physics+1; f.lastPhysics=p
    if f.answer then return f.answer(p,f.physics) end
    return not p[4].stale,v(-1),0.2
   end
   if m=="Spheres" then return f.shared end
   if m=="GetRange" then if f.noRange then return nil end; if f.sameRange then return f.shared end; return f.owned end
   if m=="Clear" then
    if o.shared then f.sharedClears=f.sharedClears+1 else f.ownedClears=f.ownedClears+1 end
    o.items={}; o.Count=0; return
   end
   if m=="Near" then
    f.nearCalls=f.nearCalls+1; local list=p[3]
    for _,target in ipairs(f.actorList) do list.items[#list.items+1]=target; list.Count=list.Count+1 end
    return
   end
   if m=="RemoveRange" then
    f.removes=(f.removes or 0)+1
    assert(o.owned,"RemoveRange must never truncate the shared TargetGrid list")
    if f.failRemove then return end
    for i=#o.items,p[1]+1,-1 do o.items[i]=nil end
    o.Count=#o.items; return
   end
   if m=="BoxEntry" then return f.entry end
   if m=="Destroy" then f.destroys=f.destroys+1; return end
   error("unexpected API call: "..tostring(o).."."..m)
  end
  local game={}
  function game.type(name)
   if name=="UnityEngine.Vector3" then return {__new=v} end
   if name=="UnityEngine.GameObject" then return {__new=function(name) f.objects=(f.objects or 0)+1; return {name=name,transform={}} end} end
   error("unexpected game.type "..name)
  end
  function game.component(target,name) f.components=f.components+1; return target.npc end
  function game.get(list,index) f.gets=f.gets+1; return list.items[index+1] end
  function game.table(list)
   f.copies=(f.copies or 0)+1; assert(list.owned,"game.table copies only the owned list")
   if f.failCopy then error("bridge conversion failure") end
   if f.badCopy then return false end
   local result={}; for i,item in ipairs(list.items) do result[i]=item end; f.copied=#result; return result
  end
  function game.setField(o,k,value) o[k]=value end
  function game.addComponent(o,name) f.adds=f.adds+1; f.proxy={transform=o.transform}; return f.proxy end
  Native.attach(A,game); f.A=A
  return f
 end
 local f=fixture(); local a,c=f.actor(2); f.overlaps={c,c}
 local contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 check(#contacts==1 and n==1,"overlap accepts one verified enemy and deduplicates its colliders")
 check(contacts[1].actor==a and contacts[1].normal.x==-1 and contacts[1].depth==0.2,"overlap preserves native normal and penetration")
 check(f.physics==1,"overlap native recheck runs once for accepted actor")
 f=fixture(); for i=1,40 do local _,x=f.actor(i+1); f.overlaps[i]=x end
 contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,{maxCandidates=100},100)
 check(#contacts==32 and n==32 and f.physics==32,"overlap reads at most the 32 native buffer slots")
 f=fixture(); for i=1,40 do local _,x=f.actor(i+1); f.overlaps[i]=x end
 contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,3)
 check(#contacts==3 and n==3 and f.physics==3,"overlap honors remaining frame budget")
 f=fixture(); a,c=f.actor(2); c.stale=true; f.overlaps[1]=c
 contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 check(#contacts==0 and n==1,"stale native overlap tail fails ComputePenetration")
 c.stale=false; a.allowed=false; contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 check(#contacts==0 and n==0,"friendly or disabled actor filtered before native test")
 a.allowed=true; c.body.obstacle={}; contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 check(#contacts==0 and n==0,"obstacle colliders excluded")
 c.body.obstacle=nil; c.shown=false; contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 check(#contacts==0 and n==0,"hidden hulls excluded")
 f=fixture(); contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,0)
 check(n==0 and f.physics==0,"zero native overlap budget performs no tests")
 f=fixture(); f.player.position=v(10); f.player.transform.position=f.player.position
 for i=1,80 do local _,x=f.actor(i+1); f.hits[i]={collider=x,distance=5} end
 contacts,n=f.A.nativeSweep(f.collision,f.player,v(),{maxCandidates=100,maxSweepMeters=300,separationSkinMeters=0.02},100)
 check(#contacts==64 and n==64 and f.physics==64,"sweep reads at most the 64 native hit slots")
 check(math.abs(contacts[1].t-0.5)<1e-9 and contacts[1].stop.x<5,"sweep keeps TOI and stops outside the enemy")
 check(f.lastPhysics[2].x==5,"sweep validates moved real shape at hit position")
 f=fixture(); a,c=f.actor(2); c.stale=true; f.player.position=v(10); f.player.transform.position=f.player.position; f.hits={{collider=c,distance=5}}
 contacts,n=f.A.nativeSweep(f.collision,f.player,v(),f.config,16)
 check(#contacts==0 and n==1,"stale ray hit cannot damage from stored distance alone")
 c.stale=false; f.hits={{collider=c,distance=-1},{collider=c,distance=11},{collider=c,distance=5}}
 contacts,n=f.A.nativeSweep(f.collision,f.player,v(),f.config,1)
 check(#contacts==1 and n==1,"invalid hit distances filtered before budget use")
 f=fixture(); f.player.position=v(301)
 contacts,n=f.A.nativeSweep(f.collision,f.player,v(),f.config,16)
 check(n==0 and f.physics==0,"teleport-sized sweep avoids native work")
 f=fixture(); f.A.nativeShapes(f.collision); f.A.nativeShapes(f.collision)
 check(f.calls.SmepShapeAt==1,"native hull shapes cached for matching collision owner")
 f.shape.enabled=false; f.A.nativeShapes(f.collision)
 check(f.calls.SmepShapeAt==2,"disabled first shape invalidates shape cache")
 f=fixture(); f.A.nativeSupplement(f.collision,f.player,nil,f.config)
 check(f.physics==0 and next(f.calls)==nil,"removed global supplement performs no native query")
 f=fixture(); a,c=f.actor(2); contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 f.overlaps={c}; contacts,n=f.A.nativeOverlap(f.collision,f.player,f.shape,f.config,16)
 c.stale=true; local normal,depth=f.A.nativeRecheck(contacts[1])
 check(normal==nil,"secondary correction rechecks stale collider")
 f.A.nativeApply(f.player,f.collision,{stop=v(7)},v(-1),0.2)
 check(f.player.position.x==7 and f.collision.lastPosition.x==7,"native apply writes player and collision history together")
 f=fixture(); a,c=f.actor(2); a.object.frozen=true
 check(f.A.nativeNpcVelocity(a).x==0,"frozen NPC velocity is zero")
 a.object.frozen=false; a.object.es2FlownFrame=1; a.object.es2Vel=v(100)
 check(f.A.nativeNpcVelocity(a).x==5,"ES2 observed velocity uses correct native units")
 a.object.es2FlownFrame=nil; a.object.smepObservedVelocity=v(2)
 check(f.A.nativeNpcVelocity(a).x==100,"SMEP observed velocity uses correct units")
 f=fixture(); a,c=f.actor(2); f.mode=2
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(#contacts==1 and n==1 and f.hulls==1,"Original mode computes a verified reusable bounds proxy contact")
 check(f.sharedClears==0 and f.shared.Count==7 and f.ownedClears==1,"Original mode owns its list and preserves shared TargetGrid index")
 check(f.nearCalls==8 and f.gets==0 and f.copies==1,"Original deduplicates spatial cells and performs one bounded list bridge copy")
 check(f.adds==1 and f.objects==1 and f.proxy.isTrigger,"Original mode creates only one trigger proxy")
 check(f.proxy.transform.position.x==1000000 and f.proxy.size.x==2,"proxy stays outside world while explicit native pose is supplied")
 check(contacts[1].proxyHalf.x==1 and contacts[1].shape.shape==f.shape,"Original contact stores proxy shape for recheck")
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.adds==1 and f.hulls==1,"Original proxy and hull template are reused")
 check(f.reads["GoF2Remake.Flight.PlayerCollision:overlaps"]==nil and f.reads["GoF2Remake.Flight.HullCollision:hits"]==nil,"Original path does not use unavailable exact-mode buffers")
 f.A.nativeReset(); check(f.destroys==1,"reset destroys only owned reusable proxy")
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.adds==2 and f.calls.SmepShapeAt==2,"reset refreshes scene-native proxy and shape caches")
 f=fixture(); f.mode=2; for i=1,10 do a=f.actor(i+1,i); f.A.nativeHull(a) end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(#contacts==8 and n==8 and f.physics==8,"Original considers at most configured eight near enemies")
 check(contacts[1].actor.id==2,"Original candidates sorted nearest first")
 f=fixture(); f.mode=2; for i=1,10 do f.actor(i+1,i) end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.hulls==1 and n==1,"Original builds at most one new NPC hull template in a frame")
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.hulls==1,"repeated same-frame Original callbacks preserve template budget")
 f.frame=2; f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.hulls==2,"next frame may build one additional template")
 f=fixture(); f.mode=2; for i=1,10 do a=f.actor(i+1,i); f.A.nativeHull(a) end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,3)
 check(n==3 and f.physics==3,"Original mode respects remaining native test budget")
 f=fixture(); f.mode=2; f.noRange=true; f.actor(2)
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(n==0 and f.sharedClears==0 and #f.warnings==1 and f.calls.GetRange==1,"missing GetRange disables fallback once without shared mutation")
 f=fixture(); f.mode=2; f.sameRange=true; f.actor(2)
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(n==0 and f.sharedClears==0 and #f.warnings==1,"GetRange returning shared list is rejected without mutating index")
 f=fixture(); f.mode=2; f.failCopy=true; f.actor(2)
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(n==0 and f.copies==1 and #f.warnings==1 and f.sharedClears==0,"failed CLR list conversion disables Original fallback once without shared mutation")
 f=fixture(); f.mode=2; a=f.actor(2); f.A.nativeHull(a); f.player.position=v(10); f.player.transform.position=f.player.position; f.entry=4
 f.answer=function(_,index) return index%2==0,v(-1),0.2 end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,v(),f.config,16)
 check(#contacts==1 and n==2 and contacts[1].t<1 and contacts[1].stop,"Original high-speed entry is confirmed by native penetration")
 check(f.calls.BoxEntry==1 and f.physics==2,"Original CCD bounds entry is only a broad-phase candidate")
 f=fixture(); f.mode=2; a=f.actor(2); f.A.nativeHull(a); f.player.position=v(10); f.player.transform.position=f.player.position; f.entry=4
 f.answer=function() return false,v(-1),0 end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,v(),f.config,16)
 check(#contacts==0 and n==2,"Original empty conservative box entry cannot cause false collision")
 f=fixture(); f.mode=2; f.actor(2); f.actorList[1].hostileToPlayer=false
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(n==0 and f.adds==0,"Original friendly targets filtered before template/proxy work")
 f=fixture(); f.mode=2; for i=1,150 do a=f.actor(i+1,i); f.A.nativeHull(a) end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(f.copied==1024 and f.copies==1 and f.removes==1 and f.gets==0 and n==8,"Original duplicates have one bounded 1024-item copy and eight native tests")
 f=fixture(); f.mode=2; f.failRemove=true; for i=1,150 do f.actor(i+1,i) end
 contacts,n=f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 f.A.nativeOriginal(f.collision,f.player,nil,f.config,16)
 check(n==0 and f.copies==nil and f.removes==1 and #f.warnings==1 and f.sharedClears==0,"failed owned-list truncation disables fallback before any unbounded bridge copy")
 check(f.calls.OverlapBoxAll==nil and f.calls.BoxCastAll==nil and f.calls.SphereCastAll==nil,"native helper never issues unbounded All physics queries")
 f=fixture(); a,c=f.actor(2)
 local actor,normal,tests=f.A.nativeSmepContact(f.collision,a.object,v(3),v(2),16)
 check(actor==a and normal.x==-1 and tests==1,"SMEP correction requires verified native hull penetration")
 c.stale=true; actor,normal,tests=f.A.nativeSmepContact(f.collision,a.object,v(3),v(2),2)
 check(actor==nil and normal==nil and tests==2,"SMEP recheck honors remaining budget even for stale collider")
 -- Exercise the real runtime's Original-mode frame and shared native budget.
 f=fixture(); f.mode=2; a=f.actor(2); f.velocity=v(100); f.damage={}; f.player.collision=f.collision
 local cfg=f.config
 cfg.enabled=true; cfg.minSpeed=10; cfg.damageDivisor=500; cfg.exponent=1.5; cfg.maxDamageFraction=0.5
 cfg.graceSeconds=0.5; cfg.releaseSeconds=0.12; cfg.teleportSpeedMps=3000; cfg.massOverrides={}; cfg.maxNativeTests=16
 function f.A.active() return true end
 function f.A.player() f.playerReads=(f.playerReads or 0)+1; return f.player end
 function f.A.playerAllowed(p) return p==f.player end
 function f.A.baseHull() return 1000 end
 function f.A.damage(actor,amount) f.damage[#f.damage+1]={actor=actor,amount=amount}; return true end
 function f.A.pushFeedback() f.feedback=(f.feedback or 0)+1 end
 local R=require("lib.runtime").new(f.A,cfg,nil,require("lib.balance")); R.ready=true; R.tick(0.1)
 local originals=0
 for i=1,20 do R.nativeUpdate(function() originals=originals+1 end,f.collision) end
 check(originals==20 and #f.damage==2 and f.damage[1].actor==a,"actual runtime settles Original-mode proxy contact once after native original")
 check(R.statistics.nativeTests==16 and f.physics==16 and f.playerReads==1,"actual Original frame shares 16-test cap and one player lookup across callbacks")
 check(R.nativeContext==nil and R.path==nil and R.target==nil,"actual Original frame releases native scope after callbacks")
 return {checks=checks}
end
