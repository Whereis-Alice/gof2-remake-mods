-- Analytic edge cases and an independent native nlerp reconstruction.
return function(G)
    local checks=0
    local function check(ok,msg) checks=checks+1;assert(ok,msg) end
    local function near(x,y,msg) check(math.abs(x-y)<1e-6,msg) end
    local function v(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
    local function norm(p)
        local d=math.sqrt(p.x*p.x+p.y*p.y+p.z*p.z)
        return v(p.x/d,p.y/d,p.z/d)
    end
    near(G.timeToIntercept(v(100),v(),200),.5,"stationary intercept")
    near(G.timeToIntercept(v(600),v(-200),200),1.5,"equal speed head-on")
    near(G.timeToIntercept(v(1200),v(-600),200),1.5,"faster incoming takes first root")
    near(G.timeToIntercept(v(300),v(0,400),500),1,"transverse intercept")
    near(G.timeToIntercept(v(300),v(-499.999999),500),.3,"stable small root")
    near(G.timeToIntercept(v(),v(40),200),0,"coincident target")
    check(not G.timeToIntercept(v(600),v(200),200),"equal speed tail chase has no finite root")
    check(not G.timeToIntercept(v(600),v(0,250),200),"transverse target outruns pursuer")
    check(not G.timeToIntercept(v(600),v(300),200),"faster fleeing roots are in the past")
    for _,fps in ipairs({4,10,15,24,30,60,120,240}) do
        local dt=1/fps
        for _,base in ipairs({2.7,3.6,4}) do
            for _,angle in ipairs({0,.03,.26,.81,math.pi/2,2.6,math.pi}) do
                local command,speed,scale=G.solve(v(),v(360*math.cos(angle),0,360*math.sin(angle)),v(),
                    v(1),v(0,0,1),540,dt,dt,1,base,6.5,true)
                local a=dt*1000*base*scale/4096
                local aim=norm(command)
                local actual=norm(v(1+(aim.x-1)*a,aim.y*a,aim.z*a))
                local delta=math.acos(math.min(1,math.max(-1,actual.x)))
                check(a>0 and a<1,"native interpolation cannot overshoot")
                check(delta<=angle+1e-6 and delta<=6.5*dt+1e-6,"step obeys angular cap and does not bounce")
                check(actual.z>=-1e-7 and (angle==0 or delta>0),"turn is toward target even facing exactly backwards")
                check(speed>0 and speed<=540 and speed*dt<300,"drive stays positive and inside native sweep")
                if angle==0 then near(speed,540,"head-on receives full baseline speed at any frame rate") end
                if angle==math.pi then check(speed<200,"reversal brakes before turning") end
            end
        end
    end
    local _,speed,_,lead=G.solve(v(),v(360),v(0,135),v(1),nil,360,.02,.02,.75,4,5.1,true)
    near(lead.y,135*360/math.sqrt(270*270-135*135),"lead accounts for web slow in world time")
    check(speed>0 and speed<=360,"web never makes the device compensate with extra drive")
    local _,_,_,_,t=G.solve(v(),v(360),v(180),v(1),nil,360,.02,.04,1,4,5.1,true)
    near(t,360/(720-180),"native player clock used separately from world velocity")
    local command=G.solve(v(),v(-99),v(),v(1),nil,360,.02,.02,1,4,5.1,false)
    check(math.abs(command.y)+math.abs(command.z)>0,"optional patch fallback can turn out of the rear dead zone")
    for _,range in ipairs({150,500}) do
        local _,_,_,lo=G.solve(v(),v(range-.001),v(0,130),v(1),nil,360,.02,.02,1,4,5.1,true)
        local _,_,_,hi=G.solve(v(),v(range+.001),v(0,130),v(1),nil,360,.02,.02,1,4,5.1,true)
        check(math.abs(hi.y-lo.y)<.01,"lead is continuous across the old range switch")
    end
    return checks
end
