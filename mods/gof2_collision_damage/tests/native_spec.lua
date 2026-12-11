-- Real native helper with CLR-shaped lists, lifecycle registration and bridge mocks.
return function(Native)
 local checks=0
 local function check(ok,msg) checks=checks+1;assert(ok,msg) end
 local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
 local function fixture()
  local f={frame=1,mode=0,physics=0,nearCalls=0,copies=0,hulls=0,adds=0,destroys=0,warnings={},overlaps={},actorList={},reads={},calls={},nextId=10000}
  f.shared={items={1,2,3},Count=3,shared=true};f.owned={items={},Count=0,owned=true};f.all={items={},Count=0,all=true}
  local transform={id=1,position=v(),rotation={},lossyScale=v(1,1,1),forward=v(1)}
  f.player={id=1,kind="player",transform=transform,position=v(),object={}}
  f.shape={id=101,enabled=true,center=v(),size=v(2,3,4),transform=transform}
  f.collision={id=100,SmepShapeCount=1,shapes={f.shape},probe={radius=3,enabled=true,transform=transform}}
  f.config={referenceSize=20,minMass=0.5,maxMass=4,maxCandidates=4,maxNativeTests=16,refreshSeconds=0.25,contactSkinMeters=0.12,graceSeconds=0.5}
  local A={}
  function f.actor(id,x)
   local target={id=id+1000,isShip=true,hostileToPlayer=true}
   local t={id=id+2000,position=v(x or id),rotation={},lossyScale=v(1,1,1),forward=v(1)}
   local npc={id=id+3000,modelGo={transform={id=id+4000,name="ship"..id,lossyScale=v(1,1,1)}},speed=1}
   local a={id=id,kind="npc",target=target,targetId=target.id,object=npc,transform=t,position=t.position,spec={ship=id},allowed=true}
   npc.actor=a;target.npc=npc
   local body={target=target,Collides=true}
   local collider={id=id+5000,transform=t,body=body,shown=true};body.colliders={collider};target.hull=body;a.collider=collider
   f.actorList[#f.actorList+1]=target
   return a,collider
  end
  function A.field(o,k,default)
   f.reads[k]=(f.reads[k] or 0)+1
   if type(o)=="string" then
    if o=="GoF2Remake.Flight.Obstacle" and k=="All" then return f.all end
    if o=="GoF2Remake.Flight.HullCollision" and k=="Mode" then return f.mode end
    if o=="GoF2Remake.Flight.PlayerCollision" and k=="overlaps" then return f.overlaps end
    return default
   end
   if type(o)=="table" then
    if k=="Active" and o.isObstacle then return o.enabled~=false and o.volumes.Count>0 end
    if o[k]~=nil then return o[k] end
   end
   return default
  end
  function A.id(o) return o and (o.id or tostring(o)) end
  function A.frame() return f.frame end
  function A.position(a) return a.position end
  function A.npc(o) return o.actor end
  function A.component(target) return target.npc end
  function A.npcAllowed(a) return a and a.allowed end
  function A.obstacleTarget(o) return o.target end
  function A.warn(code,msg) f.warnings[#f.warnings+1]={code,msg} end
  local function add(list,item) list.items[#list.items+1]=item;list.Count=#list.items end
  local function remove(list,item) for i=#list.items,1,-1 do if list.items[i]==item then table.remove(list.items,i) end end;list.Count=#list.items end
  local function invoke(o,m,...)
   local p=table.pack(...);f.calls[m]=(f.calls[m] or 0)+1
   if f.failCall==m then error("injected native call failure: "..m) end
   if m=="Spheres" then return f.shared end
   if m=="GetRange" then if f.noRange then return nil elseif f.sameRange then return f.shared else return f.owned end end
   if m=="Clear" then check(not o.shared,"never clear shared TargetGrid index");o.items={};o.Count=0;return end
   if m=="Near" then f.nearCalls=f.nearCalls+1;for _,target in ipairs(f.actorList) do add(p[3],target) end;return end
   if m=="RemoveRange" then
    check(o.owned,"truncate only independent near list")
    if f.failRemove then return end
    for i=#o.items,p[1]+1,-1 do o.items[i]=nil end;o.Count=#o.items;return
   end
   if m=="Add" then add(o,p[1]);return end
   if m=="Remove" then remove(o,p[1]);return end
   if m=="SetParent" then o.parent=p[1];o.lossyScale=p[1].lossyScale;return end
   if m=="Sphere" then return {sphere=true,center=p[1],radius=p[2]} end
   if m=="Box" then return {center=p[1],half=p[2]} end
   if m=="HullBounds" then f.hulls=f.hulls+1;return {center=v(),extents=v(1,2,3)} end
   if m=="SmepShapeAt" then return o.shapes[p[1]+1] end
   if m=="Velocity" then return f.velocity or v(100) end
   if m=="BodyOf" then return p[1].body end
   if m=="Shown" then return p[1].shown end
   if m=="ComputePenetration" then
    f.physics=f.physics+1;f.lastPhysics=p
    if f.answer then return f.answer(p,f.physics) end
    return not p[4].stale,v(-1),0.2
   end
   if m=="Destroy" then
    f.destroys=f.destroys+1;p[1].destroyed=true;if p[1].obstacle then remove(f.all,p[1].obstacle) end;return
   end
   error("unexpected native call: "..tostring(o).."."..m)
  end
  function A.call(o,m,...) local ok,a,b,c=pcall(invoke,o,m,...);if ok then return a,b,c end;return nil end
  local game={call=invoke}
  function game.type(name)
   if name=="UnityEngine.Vector3" then return {__new=v} end
   if name=="UnityEngine.GameObject" then return {__new=function(n) f.nextId=f.nextId+1;return {id=f.nextId,name=n,transform={position=v(),rotation={},lossyScale=v(1,1,1)}} end} end
   error("unexpected type: "..name)
  end
  function game.addComponent(object,name)
   check(name=="GoF2Remake.Flight.Obstacle","only native Obstacle is added")
   f.adds=f.adds+1;f.nextId=f.nextId+1
   local o={id=f.nextId,isObstacle=true,enabled=true,gameObject=object,transform=object.transform,volumes={items={},Count=0}}
   object.obstacle=o;add(f.all,o) -- Native OnEnable registers this component.
   return o
  end
  function game.setField(o,k,value)
   if f.failSet==k then f.failSet=nil;error("injected write failure: "..k) end
   if k=="size" and f.float32 then value=v(math.floor(value.x*1e7+0.5)/1e7,math.floor(value.y*1e7+0.5)/1e7,math.floor(value.z*1e7+0.5)/1e7) end
   o[k]=value
  end
  function game.table(list)
   f.copies=f.copies+1;check(list.owned,"copy independent list only");f.copied=list.Count
   if f.failCopy then error("injected copy failure") elseif f.badCopy then return false end
   local out={};for i,item in ipairs(list.items) do out[i]=item end;return out
  end
  Native.attach(A,game);f.A=A
  return f
 end
 local f=fixture();local a,c=f.actor(2)
 local oldSize=f.shape.size;local state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 check(a.target.hull.obstacle and f.all.Count==0,"Exact enables native hull contact without joining NPC avoidance list")
 check(a.target.hull.Collides and a.target.hull.flyableShip==nil,"Exact preserves native collider mode and weapon classification")
 check(f.shape.size.x>oldSize.x and f.shape.size.y>oldSize.y,"native player hull boxes get temporary contact skin")
 check(f.collision.probe.radius==3,"weapon probe radius is never expanded")
 check(f.hulls==0 and f.physics==0 and (f.reads.overlaps or 0)==0,"Exact preparation scans no model geometry or contact buffer")
 check(f.adds==1 and f.nearCalls<=27 and f.copies==1,"bounded low-frequency near query creates one reusable proxy")
 local proxy=a.target.hull.obstacle
 check(proxy.volumes.Count==1 and proxy.volumes.items[1].sphere and proxy.volumes.items[1].radius==0.001,"Exact dummy native volume supplies Active qualification only")
 f.A.nativeRestore(state)
 check(a.target.hull.obstacle==nil and f.shape.size==oldSize and f.all.Count==0,"normal restore recovers exact body and original shape")
 f.A.nativeRestore(state);check(f.all.Count==0,"restore is idempotent")
 for i=1,10 do state=f.A.nativePrepare(f.collision,f.player,f.config,i*0.01);f.A.nativeRestore(state) end
 check(f.copies==1 and f.adds==1 and f.nearCalls<=27,"idle Exact frames reuse candidates/proxy without repeated index copy")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.25);f.A.nativeRestore(state)
 check(f.copies==2 and f.adds==1,"quarter-second refresh reuses native proxy")
 f=fixture();for i=1,10 do f.actor(i+1,i) end
 state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 check(f.adds==4 and f.A.nativeStatistics.candidates==4 and f.all.Count==0,"Exact preparation keeps at most four nearest enemy proxies")
 check(f.actorList[1].hull.obstacle and f.actorList[4].hull.obstacle and not f.actorList[5].hull.obstacle,"only closest four native bodies are temporarily eligible")
 f.A.nativeRestore(state);for _,target in ipairs(f.actorList) do check(target.hull.obstacle==nil,"all Exact temporary body fields restored") end
 f=fixture();a=f.actor(2);a.allowed=false;state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 check(f.adds==0 and f.physics==0,"friendly/inactive target creates no proxy or Physics work");f.A.nativeRestore(state)
 f=fixture();a=f.actor(2);local originalObstacle={id=555};a.target.hull.obstacle=originalObstacle
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(a.target.hull.obstacle==originalObstacle and f.adds==0,"existing capital/structure obstacle remains untouched")
 for _,mode in ipairs({1,2}) do
  f=fixture();f.mode=mode;a=f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
  check(f.all.Count==1 and a.target.hull.obstacle==nil,"Mixed/Original use scoped native volume list: "..mode)
  proxy=f.all.items[1];check(proxy.volumes.Count==1 and proxy.volumes.items[1].half.x>1,"native volume uses padded cached hull bounds: "..mode)
  check(f.A.nativeObstacleActor(proxy)==a,"actual proxy PushOut identifies original enemy: "..mode)
  f.A.nativeRestore(state);check(f.all.Count==0 and f.physics==0,"Mixed/Original leave no global obstacle after frame: "..mode)
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
  check(f.hulls==1 and f.adds==1 and f.calls.Box==1,"Mixed/Original reuse model bounds and volume: "..mode)
 end
 f=fixture();f.mode=1;for i=1,5 do f.actor(i+1,i) end
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.hulls==1 and f.adds==1,"Mixed builds only one new bounds template per refresh")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.hulls==1,"same refresh window cannot restart bounds template budget")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.25);f.A.nativeRestore(state)
 check(f.hulls==2,"next refresh can build one additional nearby template")
 f=fixture();f.noRange=true;f.actor(2)
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 state=f.A.nativePrepare(f.collision,f.player,f.config,1);f.A.nativeRestore(state)
 check(#f.warnings==1 and f.calls.GetRange==1 and f.shared.Count==3 and f.copies==0,"missing independent list fails once without shared mutation")
 f=fixture();f.sameRange=true;f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(#f.warnings==1 and f.shared.Count==3 and f.nearCalls==0,"GetRange returning shared index is rejected")
 for _,flag in ipairs({"failCopy","badCopy"}) do
  f=fixture();f[flag]=true;f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  check(#f.warnings==1 and f.adds==0 and f.shared.Count==3,"invalid bridge copy preserves native behavior: "..flag)
 end
 f=fixture();for i=1,150 do f.actor(i+1,i) end
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.copied==1024 and f.copies==1 and f.calls.RemoveRange==1 and f.adds==4,"near list conversion is capped before crossing bridge")
 f=fixture();f.failRemove=true;for i=1,150 do f.actor(i+1,i) end
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.copies==0 and f.adds==0 and #f.warnings==1,"failed index truncation stops before unbounded copy")
 f=fixture();a,c=f.actor(2);f.overlaps={c,c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 local actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
 check(actor==a and tested==1 and f.physics==1,"actual native Ram identifies one matching hostile hull")
 check(f.lastPhysics[2].x==0.12,"association rewinds native shape slightly into contact surface")
 check(f.A.nativeStatistics.bufferReads==1,"contact buffer is read only on explicit actual Ram")
 f.A.nativeRestore(state)
 f=fixture();a,c=f.actor(2);c.stale=true;f.overlaps={c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
 check(actor==nil and tested==1,"stale native tail must pass actual penetration")
 f.answer=function() return true,v(1),0.2 end;actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
 check(actor==nil,"opposite contact normal cannot attribute another hull")
 f.A.nativeRestore(state)
 f=fixture();a,c=f.actor(2);f.overlaps={c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 c.shown=false;actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
 check(actor==nil and tested==0,"hidden hull rejects before Physics")
 c.shown=true;a.allowed=false;actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
 check(actor==nil and tested==0,"friendly/inactive hull rejects before Physics");f.A.nativeRestore(state)
 f=fixture();a,c=f.actor(2);f.overlaps={c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,0)
 check(actor==nil and tested==0 and f.physics==0 and (f.reads.overlaps or 0)==0,"zero remaining budget reads no contact buffer")
 f.A.nativeRestore(state)
 f=fixture();for i=1,40 do local _,collider=f.actor(i+1,i);f.overlaps[i]=collider;collider.stale=true
  collider.body.obstacle={isObstacle=true,enabled=true,landmark=false,volumes={Count=1}}
 end
 actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,3)
 check(actor==nil and tested==3 and f.physics==3,"native association honors remaining frame budget")
 f.physics=0;actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,100)
 check(actor==nil and tested==32 and f.physics==32,"native association reads at most the 32-slot buffer")
 for _,flag in ipairs({"missing","disabled","noncolliding","landmark"}) do
  f=fixture();a,c=f.actor(2);f.overlaps={c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
  if flag=="missing" then a.target.hull.obstacle=nil elseif flag=="disabled" then a.target.hull.obstacle.enabled=false
  elseif flag=="noncolliding" then a.target.hull.Collides=false else a.target.hull.obstacle.landmark=true end
  actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16)
  check(actor==nil and tested==0 and f.physics==0,"stale native hull without current contact qualification is rejected: "..flag)
  f.A.nativeRestore(state)
 end
 f=fixture();f.float32=true;a=f.actor(2);oldSize=f.shape.size
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.shape.size.x==oldSize.x and f.shape.size.y==oldSize.y and f.shape.size.z==oldSize.z,"float read-back restores original shape components")
 f=fixture();a=f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 local otherObstacle={id=600};a.target.hull.obstacle=otherObstacle;f.shape.size=v(99,88,77)
 f.A.nativeRestore(state)
 check(a.target.hull.obstacle==otherObstacle and f.shape.size.x==99 and f.shape.size.y==88,"restore preserves synchronous changes owned by another mod")
 f=fixture();a=f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 local changed=f.shape.size.x+0.0000001;f.shape.size=v(changed,f.shape.size.y,f.shape.size.z)
 f.A.nativeRestore(state)
 check(f.shape.size.x==changed,"exact size ownership preserves changes smaller than Unity Vector3 equality tolerance")
 f=fixture();a=f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 f.failSet="obstacle";local restored=pcall(f.A.nativeRestore,state)
 check(not restored and a.target.hull.obstacle~=nil,"failed restoration keeps recoverable state")
 f.A.nativeReset();check(a.target.hull.obstacle==nil and f.all.Count==0,"reset retries incomplete restoration before destroying proxies")
 f=fixture();a=f.actor(2);f.failSet="size"
 local ok=pcall(f.A.nativePrepare,f.collision,f.player,f.config,0)
 check(not ok and a.target.hull.obstacle==nil and f.all.Count==0,"partial prepare write failure rolls back prior body changes")
 f=fixture();a=f.actor(2);f.failCall="Sphere"
 ok=pcall(f.A.nativePrepare,f.collision,f.player,f.config,0)
 check(not ok and f.all.Count==0 and f.destroys==1,"proxy construction failure removes OnEnable registration and destroys owned object")
 f=fixture();a=f.actor(2);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 f.A.nativeReset();check(a.target.hull.obstacle==nil and f.all.Count==0 and f.destroys==1,"scene/reset restores fields and destroys only owned proxy")
 check(f.calls.OverlapBoxAll==nil and f.calls.SphereCastAll==nil and f.calls.BoxCastAll==nil,"native helper never runs unbounded Physics All queries")
 f=fixture();f.A.nativeGrace(f.collision,0.5);check(f.collision.graceLeft==0.5,"actual damage synchronizes native grace")
 f.collision.graceLeft=1;f.A.nativeGrace(f.collision,0.5);check(f.collision.graceLeft==1,"native grace synchronization never shortens longer protection")
 return {checks=checks}
end
