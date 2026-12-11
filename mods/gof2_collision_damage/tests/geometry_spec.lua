local geometry = require("lib.geometry")
local count = 0
local function check(value,message)
    count=count+1
    assert(value,message or ("check "..count.." failed"))
end
local function near(a,b,tolerance) return math.abs(a-b) <= (tolerance or 1e-6) end
local function v(x,y,z) return {x=x,y=y,z=z} end
local function box(x,y,z,hx,hy,hz,angle)
    angle=angle or 0
    local c,s=math.cos(angle),math.sin(angle)
    return {center=v(x,y,z),half=v(hx or 1,hy or 1,hz or 1),
        axes={v(c,s,0),v(-s,c,0),v(0,0,1)}}
end
local function move(b,x,y,z)
    return {center=v(x,y,z),half=b.half,axes=b.axes}
end

local a=box(0,0,0)
local hit=geometry.overlap(a,box(1.5,0,0))
check(hit and near(hit.depth,0.5) and near(hit.normal.x,1),"overlap depth and A-to-B normal")
check(not geometry.overlap(a,box(2.1,0,0)),"separated boxes")
check(geometry.overlap(a,box(2,0,0)),"touching boxes")
local swapped=geometry.overlap(box(1.5,0,0),a)
check(swapped and near(swapped.normal.x,-1),"normal reverses for swapped pair")
local rotated=geometry.overlap(box(0,0,0,2,0.2,0.2,math.pi/4),box(0.1,0.1,0,0.2,0.2,0.2))
check(rotated and rotated.depth>0,"rotated overlap")
check(not geometry.overlap(box(0,0,0,4,0.1,0.1,math.pi/4),box(0,1,0,0.1,0.1,0.1)),"OBB gap inside broad AABB")
local crossA={center=v(0,0,0),half=v(3,0.2,0.3),axes={
    v(-0.5918215804882245,0.8056517464689308,0.02593222474029727),
    v(-0.5311410934684153,-0.3655663083748544,-0.7643627496224269),
    v(-0.6063302365028447,-0.46614004075250015,0.6442647799698986)}}
local crossB={center=v(1.5693787490547466,-1.5105632623929326,-0.9918321300741226),half=v(2.5,0.3,0.2),axes={
    v(0.6141450225328609,0.617535301089123,0.4914021196605464),
    v(0.7423600877079904,-0.6633504853188581,-0.09416811458991914),
    v(0.2678196995672583,0.42263019950779857,-0.865826959032636)}}
check(not geometry.overlap(crossA,crossB),"3D separation found only by a cross-product axis")

local fast0,fast1=box(-10000,0,0,0.05,0.2,0.2),box(10000,0,0,0.05,0.2,0.2)
local thin=box(0,0,0,0.01,3,3)
hit=geometry.sweep(fast0,fast1,thin,thin)
check(hit and near(hit.t,(10000-0.06)/20000,1e-8),"high-speed thin target continuous contact")
check(hit and hit.normal.x>0.99,"swept normal")
check(not geometry.sweep(move(fast0,-10000,3.3,0),move(fast1,10000,3.3,0),thin,thin),"fast grazing miss")
check(geometry.sweep(move(fast0,-10000,3.2,0),move(fast1,10000,3.2,0),thin,thin),"fast tangent contact")

local chaseA0,chaseA1=box(0,0,0),box(1000,0,0)
local chaseB0,chaseB1=box(10,0,0),box(1010,0,0)
check(not geometry.sweep(chaseA0,chaseA1,chaseB0,chaseB1),"same-direction equal speed stays apart")
hit=geometry.sweep(chaseA0,box(20,0,0),chaseB0,box(20,0,0))
check(hit and near(hit.t,0.8),"relative catch-up speed")
hit=geometry.sweep(box(-10,0,0),box(10,0,0),box(10,0,0),box(-10,0,0))
check(hit and near(hit.t,0.45),"head-on relative trajectory")
hit=geometry.sweep(a,a,box(0.5,0,0),box(10,0,0))
check(hit and hit.t==0,"initial penetration is reported at frame start")
check(not geometry.sweep(a,a,box(10,0,0),box(11,0,0)),"static versus separating path")

local ra0=box(-10,0,0,2,0.2,0.2,math.pi/4)
local ra1=move(ra0,10,0,0)
local rb=box(0,0,0,0.05,2,2,-math.pi/6)
hit=geometry.sweep(ra0,ra1,rb,rb)
check(hit and hit.t>0 and hit.t<0.5,"analytic sweep with fixed rotated OBBs")
local grow0,grow1=box(0,0,0,1,1,1),box(0,0,0,5,1,1)
hit=geometry.sweep(grow0,grow1,box(5,0,0),box(5,0,0))
check(hit and near(hit.t,0.75),"linearly changing half-size")

local rotation0=box(0,0,0,4,0.1,0.2,0)
local rotation1=box(0,0,0,4,0.1,0.2,math.pi/2)
local rotationTarget=box(2,2,0,0.3,0.3,0.3)
hit=geometry.sweep(rotation0,rotation1,rotationTarget,rotationTarget)
check(hit and hit.t>0 and hit.t<1,"rotating bar contacts a target between endpoints")
check(hit and geometry.overlap(geometry.interpolate(rotation0,rotation1,hit.t),rotationTarget),"rotation result verified by narrow SAT")
local far=box(6,6,0,0.3,0.3,0.3)
check(not geometry.sweep(rotation0,rotation1,far,far),"rotating broad envelope does not become fake contact")
local above=box(0,0,2,0.3,0.3,0.3)
local absent,reason=geometry.sweep(rotation0,rotation1,above,above)
check(not absent and not reason,"overlapping swept sphere envelopes retain exact narrow-phase separation")
local smallRot0=box(-10,0,0,1,0.2,0.2,0)
local smallRot1=box(10,0,0,1,0.2,0.2,0.02)
hit=geometry.sweep(smallRot0,smallRot1,thin,thin)
check(hit and hit.t>0 and hit.t<0.5,"small rotation with fast translation")

hit=geometry.contact({box(-10,0,0),box(-20,0,0)},
    {box(10,0,0),box(10,0,0)},{a},{a},true)
check(hit and hit.indexA==1 and hit.indexB==1 and near(hit.t,0.4),"multiple shapes return earliest single contact")
check(not geometry.contact({box(-10,0,0)},{box(10,0,0)},{a},{a},false),"disabled sweep checks only endpoint")
check(geometry.contact(nil,{a},nil,{box(1,0,0)},false),"current-only shape arrays")
absent,reason=geometry.contact(nil,{a},nil,{box(10,0,0)},false)
check(not absent and not reason,"ordinary separation has no diagnostic status")
check(not geometry.overlap({center=v(0,0,0)},a),"invalid input rejected")
check(not geometry.sweep(box(0,0,0,-1,1,1),a,a,a),"negative half-size rejected")

-- Randomized axis-aligned sweeps have an independent slab oracle.
math.randomseed(73129)
local function slabOracle(a0,a1,b0,b1)
    local enter,leave=0,1
    for _,key in ipairs({"x","y","z"}) do
        local p=b0.center[key]-a0.center[key]
        local velocity=(b1.center[key]-b0.center[key])-(a1.center[key]-a0.center[key])
        local radius=a0.half[key]+b0.half[key]
        if math.abs(velocity)<1e-12 then
            if math.abs(p)>radius then return nil end
        else
            local t0,t1=(-radius-p)/velocity,(radius-p)/velocity
            if t0>t1 then t0,t1=t1,t0 end
            enter,leave=math.max(enter,t0),math.min(leave,t1)
            if enter>leave then return nil end
        end
    end
    if leave<0 or enter>1 then return nil end
    return math.max(0,enter)
end
for i=1,350 do
    local function randomBox()
        return box(math.random()*60-30,math.random()*60-30,math.random()*60-30,
            math.random()*3+0.05,math.random()*3+0.05,math.random()*3+0.05)
    end
    local aa0,bb0=randomBox(),randomBox()
    local aa1=move(aa0,math.random()*60-30,math.random()*60-30,math.random()*60-30)
    local bb1=move(bb0,math.random()*60-30,math.random()*60-30,math.random()*60-30)
    local expected=slabOracle(aa0,aa1,bb0,bb1)
    local actual=geometry.sweep(aa0,aa1,bb0,bb1)
    check((actual~=nil)==(expected~=nil),"random slab presence "..i)
    if expected then check(near(actual.t,expected,1e-5),"random slab time "..i) end
end
return {checks=count}
