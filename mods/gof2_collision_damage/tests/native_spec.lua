-- Real native helper with CLR-shaped lists, lifecycle registration and bridge mocks.
return function(Native)
 local checks=0
 local function check(ok,msg) checks=checks+1;assert(ok,msg) end
 local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
 local function fixture()
  local f={frame=1,mode=0,physics=0,nearCalls=0,copies=0,hulls=0,adds=0,destroys=0,warnings={},overlaps={},actorList={},reads={},calls={},nextId=10000}
   local function list(items,flags)
    local result=flags or {}
    result.items=items or {};result.Count=#result.items
    function result:Clear()
     check(not self.shared,"never clear shared TargetGrid index")
     self.items={};self.Count=0;f.listClears=(f.listClears or 0)+1
    end
    return result
   end
   f.shared=list({1,2,3},{shared=true});f.owned=list(nil,{owned=true});f.all=list(nil,{all=true})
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
    if k=="position" and o.parent then local p=o.parent.position;local q=o.localPosition or v();local s=o.parent.lossyScale;return v(p.x+q.x*s.x,p.y+q.y*s.y,p.z+q.z*s.z) end
    if o[k]~=nil then return o[k] end
   end
   return default
  end
  function A.id(o) return o and (o.id or tostring(o)) end
  function A.frame() return f.frame end
  function A.position(a) return a.position end
  function A.place(a,p) a.position=p;a.transform.position=p;f.placed=p;f.places=(f.places or 0)+1 end
  function A.npc(o) return o.actor end
  function A.component(target) return target.npc end
  function A.npcAllowed(a) return a and a.allowed end
  function A.obstacleTarget(o) return o.target end
  function A.warn(code,msg) f.warned=f.warned or {};if not f.warned[code] then f.warned[code]=true;f.warnings[#f.warnings+1]={code,msg} end end
  local function add(list,item) list.items[#list.items+1]=item;list.Count=#list.items end
  local function remove(list,item) for i=#list.items,1,-1 do if list.items[i]==item then table.remove(list.items,i) end end;list.Count=#list.items end
  local function invoke(o,m,...)
   local p=table.pack(...);f.calls[m]=(f.calls[m] or 0)+1
   if f.failCall==m then error("injected native call failure: "..m) end
   if m=="Spheres" then return f.shared end
   if m=="GetRange" then if f.noRange then return nil elseif f.sameRange then return f.shared else return f.owned end end
    if m=="Clear" then check(false,"Clear must use the public CLR List method");return end
   if m=="Near" then f.nearCalls=f.nearCalls+1;for _,target in ipairs(f.actorList) do add(p[3],target) end;return end
   if m=="RemoveRange" then
    check(o.owned,"truncate only independent near list")
    if f.failRemove then return end
    for i=#o.items,p[1]+1,-1 do o.items[i]=nil end;o.Count=#o.items;return
   end
   if m=="Add" then add(o,p[1]);return end
   if m=="Remove" then remove(o,p[1]);return end
   if m=="SetParent" then o.parent=p[1];o.lossyScale=p[1].lossyScale;return end
   if m=="InverseTransformVector" then return v(p[1].x/o.lossyScale.x,p[1].y/o.lossyScale.y,p[1].z/o.lossyScale.z) end
   if m=="TransformPoint" then local world=A.field(o,"position");return v(world.x+p[1].x*o.lossyScale.x,world.y+p[1].y*o.lossyScale.y,world.z+p[1].z*o.lossyScale.z) end
   if m=="Sphere" then return {sphere=true,center=p[1],radius=p[2]} end
   if m=="Box" then return {center=p[1],half=p[2]} end
   if m=="RayDistance" or m=="Touches" or m=="PushOut" then
    local owner=A.field(o.transform,"position")
    local from=v(p[1].x-owner.x,p[1].y-owner.y,p[1].z-owner.z)
    local nearest=math.huge
    for _,volume in ipairs(o.volumes.items) do
     local c=volume.center or v()
     local q=v(from.x-c.x,from.y-c.y,from.z-c.z)
     if m=="PushOut" then
      if volume.sphere then
       local magnitude=math.sqrt(q.x*q.x+q.y*q.y+q.z*q.z)
       if magnitude>1e-6 and magnitude<volume.radius then from=v(c.x+q.x*volume.radius/magnitude,c.y+q.y*volume.radius/magnitude,c.z+q.z*volume.radius/magnitude) end
      elseif math.abs(q.x)<volume.half.x and math.abs(q.y)<volume.half.y and math.abs(q.z)<volume.half.z then
       local best,chosen,movement=math.huge,"x",0
       for _,axis in ipairs({"x","y","z"}) do
        local hi,lo=q[axis]-volume.half[axis],q[axis]+volume.half[axis]
        if math.abs(hi)<best then best,chosen,movement=math.abs(hi),axis,hi end
        if math.abs(lo)<best then best,chosen,movement=math.abs(lo),axis,lo end
       end
       from[chosen]=from[chosen]-movement
      end
     elseif m=="Touches" then
      if volume.sphere then
       if q.x*q.x+q.y*q.y+q.z*q.z<volume.radius*volume.radius then return true,0 end
      elseif math.abs(q.x)<volume.half.x and math.abs(q.y)<volume.half.y and math.abs(q.z)<volume.half.z then return true,0 end
     elseif volume.sphere then
      local d=p[2];local b=q.x*d.x+q.y*d.y+q.z*d.z;local cc=q.x*q.x+q.y*q.y+q.z*q.z-volume.radius*volume.radius
      if cc<0 then nearest=0 elseif b<0 then local disc=b*b-cc;if disc>=0 then nearest=math.min(nearest,-b-math.sqrt(disc)) end end
     else
      local enter,leave=0,math.huge
      for _,axis in ipairs({"x","y","z"}) do
       local d=p[2][axis]
       if math.abs(d)<1e-12 then if math.abs(q[axis])>volume.half[axis] then enter=math.huge;break end
       else
        local a,b=(-volume.half[axis]-q[axis])/d,(volume.half[axis]-q[axis])/d
        if a>b then a,b=b,a end;enter=math.max(enter,a);leave=math.min(leave,b)
        if leave<enter then enter=math.huge;break end
       end
      end
      nearest=math.min(nearest,enter)
     end
    end
    if m=="Touches" then return false,-1 elseif m=="PushOut" then return v(owner.x+from.x,owner.y+from.y,owner.z+from.z) end
    return nearest
   end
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
   if m=="BoxCast" or m=="SphereCast" then
    f.castCalls=(f.castCalls or 0)+1;f.lastCast=p
    if f.castAnswer then return f.castAnswer(p,f.castCalls,m) end
    return f.castHit~=nil,f.castHit
   end
   if m=="Destroy" then
    f.destroys=f.destroys+1;p[1].destroyed=true;if p[1].obstacle then remove(f.all,p[1].obstacle) end;return
   end
   error("unexpected native call: "..tostring(o).."."..m)
  end
  function A.call(o,m,...) local ok,a,b,c=pcall(invoke,o,m,...);if ok then return a,b,c end;return nil end
  local game={call=invoke}
  function game.patch(class,method,fn)
   check(class=="GoF2Remake.Flight.PlayerCollision" and (method=="SweepHulls" or method=="Velocity"),"only skill sweep and scoped Ram replay patches are added")
   if method=="SweepHulls" then f.patchInstalls=(f.patchInstalls or 0)+1
   else f.velocityPatchInstalls=(f.velocityPatchInstalls or 0)+1 end
   f.patchFns=f.patchFns or {};f.nextId=f.nextId+1;f.patchFns[f.nextId]={method=method,fn=fn};return f.nextId
  end
  function game.off(handle)
   if f.failOff then f.failOff=false;error("injected patch off failure") end
   local patch=f.patchFns[handle]
   if patch and patch.method=="SweepHulls" then f.patchRemoves=(f.patchRemoves or 0)+1
   elseif patch and patch.method=="Velocity" then f.velocityPatchRemoves=(f.velocityPatchRemoves or 0)+1 end
   f.patchFns[handle]=nil;return true
  end
  function game.type(name)
   if name=="UnityEngine.Vector3" then return {__new=v} end
   if name=="UnityEngine.GameObject" then return {__new=function(n) f.nextId=f.nextId+1;return {id=f.nextId,name=n,transform={position=v(),localPosition=v(),rotation={},lossyScale=v(1,1,1)}} end} end
   error("unexpected type: "..name)
  end
  function game.addComponent(object,name)
   check(name=="GoF2Remake.Flight.Obstacle","only native Obstacle is added")
   f.adds=f.adds+1;f.nextId=f.nextId+1
   local o={id=f.nextId,isObstacle=true,enabled=true,gameObject=object,transform=object.transform,volumes=list()}
   object.obstacle=o;add(f.all,o) -- Native OnEnable registers this component.
   return o
  end
  function game.setField(o,k,value)
   if f.failSet==k then f.failSet=nil;error("injected write failure: "..k) end
   if k=="size" and f.float32 then value=v(math.floor(value.x*1e7 + 0.5)/1e7,math.floor(value.y*1e7 + 0.5)/1e7,math.floor(value.z*1e7 + 0.5)/1e7) end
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
 do
  local test=fixture()
  test.velocity=v()
  local velocity,known=test.A.nativePlayerVelocity(test.collision)
  check(known==true and velocity.x==0,"native zero velocity identifies a stationary player")
  test.failCall="Velocity"
  velocity,known=test.A.nativePlayerVelocity(test.collision)
  check(known==false and velocity.x==0,"missing bridge velocity is flagged despite the physics fallback")
  test.player.object={Model={FreeFlight=false},transform={forward=v(0,0,1)},SpeedMetersPerSecond=360}
  velocity,known=test.A.nativePlayerVelocity(test.collision,test.player)
  check(known and velocity.z==360 and velocity.x==0,"original mode can rebuild actual m/s from the nose and native gauge")
  test.player.object.Model={FreeFlight=true,FreeVelocity=v(-1,2,7)}
  test.player.object.metersPerUnit=.05
  velocity,known=test.A.nativePlayerVelocity(test.collision,test.player)
  check(known and velocity.x==-50 and velocity.y==100 and velocity.z==350,"free mode preserves inertia and converts raw units exactly once")
  test.player.object.Model.FreeVelocity=nil
  velocity,known=test.A.nativePlayerVelocity(test.collision,test.player)
  check(not known,"missing free vector cannot be faked from the nose gauge")
  local actor=test.actor(2)
  actor.object.speed=nil
  velocity,known=test.A.nativeNpcVelocity(actor)
  check(known==false and velocity.x==0,"NPC speed read failure is distinguishable from a parked NPC")
  actor.object.parked=true
  velocity,known=test.A.nativeNpcVelocity(actor)
  check(known~=false and velocity.x==0,"a parked NPC has a known zero speed")
 end
 local f=fixture();local a,c=f.actor(2)
 local oldSize=f.shape.size;local state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 check(a.target.hull.obstacle and f.all.Count==0,"Exact enables native hull contact without joining NPC avoidance list")
 check(a.target.hull.Collides and a.target.hull.flyableShip==nil,"Exact preserves native collider mode and weapon classification")
 check(f.shape.size.x>oldSize.x and f.shape.size.y>oldSize.y,"native player hull boxes get temporary contact skin")
 check(f.collision.probe.radius==3,"weapon probe radius is never expanded")
 check(f.hulls==0 and f.physics==0 and (f.reads.overlaps or 0)==0,"Exact preparation scans no model geometry or contact buffer")
 check(f.adds==1 and f.nearCalls<=27 and f.copies==1,"bounded low-frequency near query creates one reusable proxy")
   check(f.listClears==1,"near TargetGrid list uses its public CLR Clear method")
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
   check(f.listClears==2,"near and collision-volume lists use public CLR Clear methods: "..mode)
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
 f=fixture();a,c=f.actor(2);f.overlaps={c};state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 actor,tested=f.A.nativeRamContact(f.collision,f.player,v(-1),f.config,16,v(-0.8,0,0))
 check(actor==a and tested==1 and math.abs(f.lastPhysics[2].x-0.92)<1e-9,
  "hull association rewinds the measured native push-out distance plus contact skin")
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
 local savedVelocity=v(120,30,-15)
 local function velocityOriginal() return v(500) end
 check(f.A.nativeVelocity(velocityOriginal,f.collision).x==500,"normal native velocity reads pass through unchanged")
 f.A.nativeReplayRam(function(collision)
  local velocity=f.A.nativeVelocity(velocityOriginal,collision)
  check(velocity.x==120 and velocity.y==30 and velocity.z==-15,"replayed Ram uses the captured contact velocity")
  local other=f.A.nativeVelocity(velocityOriginal,{})
  check(other.x==500,"replay velocity never overrides another collision controller")
 end,f.collision,v(-1),savedVelocity)
 check(f.A.nativeVelocity(velocityOriginal,f.collision).x==500,"replay velocity is cleared after native Ram")
 local replayOk=pcall(f.A.nativeReplayRam,function() error("replay damage failure") end,f.collision,v(-1),savedVelocity)
 check(not replayOk and f.A.nativeVelocity(velocityOriginal,f.collision).x==500,"replay exception restores native velocity ownership")
 check(f.velocityPatchInstalls==2 and f.velocityPatchRemoves==2,
  "Velocity patch exists only around each ambiguous Ram replay and is removed on success or exception")
 for _,mode in ipairs({1,2}) do
  f=fixture();f.mode=mode;a=f.actor(2,20)
  state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;f.collision.hasLastPosition=true;f.collision.lastPosition=v();f.player.position=v(40);f.player.transform.position=f.player.position
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1)
  check(f.placed and f.placed.x>15.87 and f.placed.x<15.90,"fast crossing is stopped inside native volume: "..mode)
  check(f.calls.RayDistance==1 and f.A.nativeStatistics.sweptContacts==1,"one native volume ray confirms crossing: "..mode)
  check(f.physics==0 and (f.reads.overlaps or 0)==0,"primitive CCD uses no extra Physics or hull arrays: "..mode)
  check(f.A.nativeObstacleActor(f.all.items[1])==a,"CCD contact preserves direct native volume attribution: "..mode)
  f.A.nativeRestore(state);check(f.all.Count==0,"CCD returns all owned obstacles after scope: "..mode)
  f=fixture();f.mode=mode;f.actor(2,20);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;f.collision.hasLastPosition=true;f.collision.lastPosition=v(0,100);f.player.position=v(40,100);f.player.transform.position=f.player.position
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
  check(f.places==nil and f.physics==0,"parallel grazing ray cannot invent a hit: "..mode)
  f=fixture();f.mode=mode;f.actor(2,20);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;f.collision.hasLastPosition=true;f.collision.lastPosition=v(20);f.player.position=v(40);f.player.transform.position=f.player.position
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
  check(f.places==nil,"leaving an already overlapping volume never rewinds contact: "..mode)
  f=fixture();f.mode=mode;f.actor(2,20);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;f.collision.hasLastPosition=true;f.collision.lastPosition=v();f.player.position=v(301);f.player.transform.position=f.player.position
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
  check(f.places==nil and f.calls.RayDistance==nil,"teleport-sized player step has no primitive sweep: "..mode)
  f=fixture();f.mode=mode;a=f.actor(2,20);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;a.position=v(-20);a.transform.position=a.position;f.collision.hasLastPosition=true;f.collision.lastPosition=v()
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);local movedProxy=f.all.items[1]
  local pushed=f.A.call(movedProxy,"PushOut",f.player.position)
  check(pushed and math.abs(pushed.x)<0.01,"native counter-push remains local to the stationary player: "..mode)
  f.A.nativeRestore(state)
  check(f.placed and f.placed.x==0 and f.player.position.x==0,"moving NPC crossing never drags stationary player off their trajectory: "..mode)
  check(f.all.Count==0 and movedProxy.transform.localPosition.x==0,"moving NPC proxy pose is returned with scope: "..mode)
  f=fixture();f.mode=mode;a=f.actor(2,100);a.transform.lossyScale=v(2,2,2)
  state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
  f.frame=2;a.position=v(-100);a.transform.position=a.position;f.collision.hasLastPosition=true;f.collision.lastPosition=v()
  state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);movedProxy=f.all.items[1]
  check(f.placed and f.placed.x==0 and a.position.x==-100,"large NPC-only crossing preserves both real ship trajectories: "..mode)
  pushed=f.A.call(movedProxy,"PushOut",f.player.position);check(pushed and math.abs(pushed.x)<0.01,"scaled historical proxy produces only a small native push: "..mode)
  f.A.nativeRestore(state);check(movedProxy.transform.localPosition.x==0,"inverse scaled temporary proxy position restores exactly: "..mode)
 end
 f=fixture();f.mode=0;f.actor(2,20);f.collision.hasLastPosition=true;f.collision.lastPosition=v();f.player.position=v(40);f.player.transform.position=f.player.position
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.calls.RayDistance==nil and f.calls.Touches==nil and f.places==nil,"normal Exact frames retain native mesh path without primitive CCD")
 f=fixture();f.mode=1;for i=1,5 do f.actor(i+1,i*20) end
 local wanted=f.actorList[5]
 local accepted=f.A.nativePriority(wanted,0,0.5);check(accepted,"local hostile skill target is accepted")
 check(not f.A.nativePriorityReady(wanted,0),"priority cannot report ready before native scope")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 check(f.A.nativePriorityReady(wanted,0),"priority target warms first despite being fifth-nearest")
 check(f.A.nativeStatistics.priorityId==wanted.id and f.adds==1 and f.hulls==1,"priority is bounded and owns first primitive template")
 f.A.nativeRestore(state);check(f.all.Count==0,"priority preparation cannot expand NPC avoidance")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);local oldAdds=f.adds
 f.A.nativeClearPriority(wanted)
 check(f.all.Count>0 and f.adds==oldAdds,"clearing a lease leaves current native scope intact")
 f.A.nativeRestore(state);check(f.all.Count==0 and not f.A.nativePriorityReady(wanted,0.1),"lease clears after normal native scope restoration")
 f=fixture();f.mode=0;a=f.actor(2);accepted=f.A.nativePriority(a.target,0,0.25);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(accepted and f.A.nativePriorityReady(a.target,0.1),"Exact priority becomes ready on native hull qualification")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.3);f.A.nativeRestore(state)
 check(not f.A.nativePriorityReady(a.target,0.3),"expired priority lease cannot remain ready")
 f=fixture();f.noRange=true;a=f.actor(2);accepted=f.A.nativePriority(a.target,0,1)
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(accepted and f.A.nativePriorityReady(a.target,0) and f.nearCalls==0,"explicit priority needs no whole-fleet index fallback")
 f=fixture();a=f.actor(2);a.allowed=false;accepted=f.A.nativePriority(a.target,0,1)
 check(not accepted and f.adds==0,"friendly/invalid explicit target is rejected without native state mutation")
 f=fixture();a=f.actor(2);a.target.hull=nil
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.adds==1 and #f.warnings==1 and f.all.Count==0,"missing Exact hull degrades only that ship to a reusable native volume")
 f=fixture();f.mode=2;a=f.actor(2,100)
 local originalObstacle={id=888,isObstacle=true,enabled=true,transform=a.transform,volumes={items={{center=v(),half=v(4,4,4)}},Count=1}}
 a.target.hull.obstacle=originalObstacle;a.object.obstacle=originalObstacle;f.all.items={originalObstacle};f.all.Count=1
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 f.frame=2;a.position=v(-100);a.transform.position=a.position;f.collision.hasLastPosition=true;f.collision.lastPosition=v()
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.placed==nil and originalObstacle.transform.position.x==-100 and f.all.Count==1,"existing native obstacle owners are never rewound for NPC-only crossing")
 f=fixture();a=f.actor(2);f.A.nativePriority(a.target,0,0.5)
 state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.patchInstalls==1 and f.A.nativeStatistics.skillSweepPatchActive,"Exact priority owns one temporary native sweep recorder")
 f.A.nativePriority(a.target,0.1,0.5);state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.patchInstalls==1 and f.copies==1,"renewing same target only extends lease and never reinstalls/refreshes")
 f.A.nativeClearPriority(a.target);check(f.patchRemoves==1 and not f.A.nativeStatistics.skillSweepPatchActive,"clearing skill restores original sweep method")
 f=fixture();a=f.actor(2);f.A.nativePriority(a.target,0,1);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 f.mode=1;check(not f.A.nativePriorityReady(a.target,0.1),"mode change invalidates prior readiness before native preparation")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.patchRemoves==1 and f.A.nativePriorityReady(a.target,0.1),"switching to primitive mode removes recorder and prepares a native volume")
 f=fixture();f.mode=1;a=f.actor(2);f.A.nativePriority(a.target,0,1);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 check(f.patchInstalls==nil,"primitive modes need no dynamic mesh sweep recorder")
 f=fixture();a=f.actor(2);f.A.nativePriority(a.target,0,0.25);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.3);f.A.nativeRestore(state)
 check(f.patchRemoves==1,"expired skill lease removes native sweep recorder")
 f=fixture();a=f.actor(2);f.A.nativePriority(a.target,0,1);state=f.A.nativePrepare(f.collision,f.player,f.config,0);f.A.nativeRestore(state)
 f.failOff=true;f.A.nativeClearPriority(a.target);check(f.A.nativeStatistics.skillSweepPatchActive,"failed off retains retryable recorder ownership")
 state=f.A.nativePrepare(f.collision,f.player,f.config,0.1);f.A.nativeRestore(state)
 check(f.patchRemoves==1 and not f.A.nativeStatistics.skillSweepPatchActive,"next scope retries failed recorder removal")
 local function stoppedFixture(sphere)
  local x=fixture();local enemy=x.actor(2,31);x.collision.probe.radius=sphere and 3 or 10
  if sphere then x.shape.size=nil;x.shape.radius=3 end
  x.A.nativePriority(enemy.target,0,1);x.player.position=v(40);x.player.transform.position=x.player.position
  local owned=x.A.nativePrepare(x.collision,x.player,x.config,0)
  local recorder;for _,patch in pairs(x.patchFns) do if patch.method=="SweepHulls" then recorder=patch.fn end end
  local originals=0
  recorder(function() originals=originals+1;x.player.position=v(sphere and 27 or 20);x.player.transform.position=x.player.position end,x.collision)
  check(originals==1 and x.A.nativeRefinePending(),"only actual native sweep stop records a skill refinement")
  x.castHit={collider=enemy.collider,distance=sphere and 0.002 or 8.882}
  return x,enemy,owned,recorder
 end
 f,a,state=stoppedFixture(false)
 local refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(refined and tested==1 and math.abs(f.player.position.x-28.882)<1e-7,"actual native BoxCast advances only to target surface")
 check(f.lastCast.n==8 and f.lastCast[4]==nil and f.lastCast[7]==16777216 and f.lastCast[8]==1,"BoxCast uses explicit middle out placeholder and native hull mask")
 check((f.reads.overlaps or 0)==0 and f.physics==0,"skill mesh refinement reads no 32/64 native arrays")
 f.A.nativeFinishRefine(f.collision,f.player);check(f.collision.lastPosition.x==f.player.position.x,"native sweep history follows refined player contact")
 f.A.nativeRestore(state);f.A.nativeReset();check(f.patchRemoves==1 and f.all.Count==0,"scene/reset removes dynamic recorder and restores owned fields")
 f,a,state=stoppedFixture(false)
 for i=2,9 do f.collision.shapes[i]={id=200+i,enabled=true,center=v(),size=v(2,3,4),transform=f.player.transform} end
 f.collision.SmepShapeCount=9;refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(refined and tested==8 and f.castCalls==8,"skill refinement never casts more than eight native player boxes")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(false)
 for i=2,8 do f.collision.shapes[i]={id=200+i,enabled=true,center=v(),size=v(2,3,4),transform=f.player.transform} end
 f.collision.SmepShapeCount=8
 f.castAnswer=function(_,index) if index==8 then return true,{collider={body={target={id=999}}},distance=1} end;return true,f.castHit end
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(not refined and tested==8 and f.places==nil,"nearest blocker from any player hull slice prevents refinement")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(false);f.castHit.collider={body={target={id=999}},transform={}}
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(not refined and tested==1 and f.places==nil,"first environment/friendly collider blocks skill refinement")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(false);f.castHit.collider={body={target={id=1}},transform={}};f.castHit.distance=0
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(not refined and f.places==nil,"own player hull at zero distance is safely rejected without changing layers")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(false);f.player.position=v(20.01);f.player.transform.position=f.player.position
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(not refined and tested==0 and f.castCalls==nil,"other post-sweep displacement invalidates refinement proof")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(false);refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,1)
 check(not refined and tested==0 and f.castCalls==nil,"refinement reserves real Ram association budget")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(true);refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(refined and tested==2 and f.physics==1 and f.lastCast[4]==nil,"sphere-only native stop requires actual penetration confirmation")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(true);f.shape.center=v(-2);f.castHit.distance=2.002
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(refined and math.abs(f.lastCast[1].x-24.998)<1e-7,"sphere cast uses transformed nonzero collider center")
 check(math.abs(f.lastPhysics[2].x-29.002)<1e-7,"sphere penetration uses transform pose rather than applying collider center twice")
 f.A.nativeRestore(state);f.A.nativeReset()
 f,a,state=stoppedFixture(true);f.answer=function() return false,v(-1),0 end
 refined,tested=f.A.nativeRefinePriority(f.collision,f.player,f.config,16)
 check(not refined and tested==2 and f.places==nil,"unconfirmed sphere tangent never becomes fake collision damage")
 f.A.nativeRestore(state);f.A.nativeReset()
 f=fixture();a=f.actor(2);f.A.nativePriority(a.target,0,1);state=f.A.nativePrepare(f.collision,f.player,f.config,0)
 local recorder;for _,patch in pairs(f.patchFns) do if patch.method=="SweepHulls" then recorder=patch.fn end end
 local originalCalls=0;local ok=pcall(recorder,function() originalCalls=originalCalls+1;error("native sweep failure") end,f.collision)
 check(not ok and originalCalls==1 and not f.A.nativeRefinePending(),"throwing native sweep is never rerun or recorded")
 f.A.nativeRestore(state);f.A.nativeReset();check(f.patchRemoves==1,"exception cleanup restores temporary sweep recorder")
 return {checks=checks}
end
