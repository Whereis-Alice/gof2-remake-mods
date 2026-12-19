"""Generate the custom additive masks and the game's CustomRiteFx document."""
import json
from pathlib import Path
import numpy as np
from PIL import Image

FX=Path(__file__).resolve().parents[1]/"fx"
FX.mkdir(exist_ok=True)


def texture(name, values):
    values=np.clip(values*255,0,255).astype("uint8")
    Image.fromarray(values).convert("RGB").save(FX/(name+".png"),optimize=True)


y,x=np.mgrid[-1:1:512j,-1:1:512j]
r=np.hypot(x,y)
a=np.arctan2(y,x)
g=lambda t:np.exp(-t*t)
edge=np.clip((1-r)*8,0,1)
texture("core",(.5*g(r/.29)+.79*g(r/.13)+.22*g(r/.59))*edge)
# Segmented ion arcs leave the centre unobstructed, even in chase view.
segments=np.clip(1.9*np.sin(6*a)+1.24,0,1)
ticks=(np.cos(a*48)>.83)*(.5+.5*np.cos(a*12)**2)
texture("coil",segments*(.82*g((r-.79)/.016)+.24*g((r-.79)/.07))
        +.38*g((r-.73)/.008)+.65*ticks*g((r-.86)/.033))
ripple=.012*np.sin(15*a+np.sin(9*a))+.006*np.sin(43*a)+.003*np.cos(61*a)
arc=g((r-.72-ripple)/.015)+.24*g((r-.72)/.054)
texture("wave",(.58+.40*np.cos(a*3+.7*np.cos(4*a)))*arc+.32*g((r-.65+ripple*1.8)/.012)
        +.19*g((r-.55)/.16)*(.6+.4*np.cos(a*32)))
texture("flare",(.95*g(y/.024)*g(x/.45)+.2*g(y/.105)*g(x/.46)+.9*g(r/.14)+.25*g(r/.35))*edge)


def emit(image, color, life, size, count=1, **kw):
    d=dict(image="fx/"+image+".png", color=color, life=life, size=size, duration=.06, inherit=0,
           bursts=[0,count], alphaOverLife=[1,.72,.35,0])
    d.update(kw)
    if not count: del d["bursts"]
    return d


def flash(color,span,life=.12):
    return dict(light=span,lightIntensity=2.4,color=color,bursts=[0,1],life=[life],
                alphaOverLife=[.8,1,.32,0],sizeOverLife=[.5,1,.87,.62])


def jet(side):
    # "forward" fixes the cone to +Z. A negative velocity ejects aft.
    return emit("core",[.34,1.53,2.40],[.09,.165],[31,49],0,duration=26,rate=39,
                forward=True,at=[side*114,-7,-164],sphere=10,speed=[-3540,-2540],stretch=3.6,
                sizeOverLife=[1,1,.69,.26],alphaOverLife=[.67,.65,.3,0],**{"local":True})


def sparks(color,count):
    return emit("core",color,[.12,.38],[5,17],count,speed=[880,3350],sphere=22,
                drag=2.9,stretch=5.3,alphaOverLife=[1,1,.73,.24,0],
                colorOverLife=[1,1,1,1,.83,.58,1,.35,.1])


cyan=[.38,1.51,2.18]
amber=[2.6,1.18,.31]
red=[2.8,.63,.16]
bank={
    "start":{"emitters":[
        emit("coil",cyan,[.49],[850],at=[0,0,-52],spin=[-105],sizeOverLife=[1,.96,.76,.61,.36],
             alphaOverLife=[0,.23,.33,.5,0],**{"local":True}),
        emit("coil",[.19,.8,1.42],[.32],[735],bursts=[.12,1],spin=[137],
             sizeOverLife=[1,.87,.70,.55],alphaOverLife=[0,.48,.37,0],**{"local":True}),
        emit("core",cyan,[.20,.29],[11,24],20,sphere=315,speed=[-1000,-740],stretch=2.1,
             bursts=[0,18,.112,13,.211,13],alphaOverLife=[0,.5,.8,0],**{"local":True})
    ]},
    "appear":{"emitters":[
        emit("coil",cyan,[.29],[1080],sizeOverLife=[.35,.76,.93,1],alphaOverLife=[.67,.37,.19,0]),
        emit("flare",[.49,1.6,2.3],[.14],[710],at=[0,0,-105],sizeOverLife=[.5,1,.62,.24]),
        emit("core",[.37,1.48,2.35],[.08,.29],[7,25],25,sphere=175,forward=True,
             speed=[-2800,-600],stretch=3.9,drag=2.2),
        flash([.33,.74,1],580,.15)
    ]},
    "loop":{"emitters":[jet(-1),jet(1),
        emit("core",[.27,1.13,1.65],[.068,.13],[12,30],0,duration=26,rate=24,forward=True,
             sphere=172,speed=[-1460,-920],at=[0,0,-123],alphaOverLife=[0,.47,.24,0],stretch=3)
    ]},
    "end":{"emitters":[
        emit("core",[.23,.88,1.15],[.13,.31],[9,26],16,sphere=110,speed=[90,510],drag=3.0),
        emit("coil",[.27,1.06,1.28],[.21],[610],alphaOverLife=[.29,.16,0],sizeOverLife=[.56,.81,1])
    ]},
    "absorb":{"emitters":[
        emit("wave",[.26,1.42,2.48],[.38],[1020],sizeOverLife=[.18,.68,.91,1],spin=[68],
             alphaOverLife=[1,.82,.46,.19,0]),
        emit("wave",[.37,.93,1.93],[.26],[822],bursts=[.042,1],spin=[-96],sizeOverLife=[.16,.76,1]),
        emit("flare",cyan,[.145],[724],sizeOverLife=[.31,1,.78,.62]),
        emit("core",cyan,[.12,.29],[10,25],19,sphere=42,speed=[630,1780],stretch=2.6,drag=3.9),
        flash([.2,.61,1],680,.17)
    ]},
    "fury":{"emitters":[
        emit("flare",[2.3,1.62,.68],[.151],[810],sizeOverLife=[.4,.98,.66,.36]),
        sparks(amber,33),
        emit("core",[1.8,.61,.19],[.23,.46],[7,20],18,sphere=30,speed=[410,1420],drag=5.2,
             noise=[145,135],sizeOverLife=[.65,1,.34,.14]),
        flash([1,.54,.19],570)
    ]},
    "hit":{"emitters":[
        emit("flare",[2.7,1.31,.52],[.145],[820],spin=[20],sizeOverLife=[.47,1,.77,.34]),
        sparks(amber,29),
        emit("core",red,[.15,.31],[118,222],6,sphere=53,speed=[180,740],drag=3.5,
             sizeOverLife=[.35,1,.73,.51],alphaOverLife=[.68,.55,.28,0]),
        emit("core",[2.23,.47,.135],[.23,.55],[12,34],26,bursts=[0,18,.06,8],
             sphere=34,speed=[380,1610],drag=2.1,noise=[165,132],stretch=1.9,
             sizeOverLife=[1,.82,.62,.21],alphaOverLife=[1,1,.58,0]),
        flash([1,.32,.1],740,.19)
    ]}
}
for slot,name in {"vanish":"prime","appear":"ignite","loop":"burn","end":"vent",
                  "absorb":"shield","fury":"armor","hit":"hull"}.items():
    bank[slot+"Sound"]=["fx/"+name+".ogg"]
(FX/"ram.json").write_text(json.dumps(bank,indent=2)+"\n",encoding="utf8")
