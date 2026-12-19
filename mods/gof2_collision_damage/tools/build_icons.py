"""Offline supersampled render of an original three-stage propulsion assembly."""
import argparse
import math
from pathlib import Path
from PIL import Image,ImageDraw,ImageFilter,ImageChops
import numpy as np

OUT=Path(__file__).resolve().parents[1]/"icons"
OUT.mkdir(exist_ok=True)
S=5
W,H=180*S,88*S
sine,cosine=math.sin,math.cos
angle=.30
depth=.41
c=math.sqrt(1-depth*depth)
u=np.array([c*cosine(angle),c*sine(angle),depth])
v=np.array([-sine(angle),cosine(angle),0])
w=np.cross(u,v)
light=np.array([-.32,.8,.51])
halfway=light+[0,0,1]
halfway/=np.linalg.norm(halfway)
steel=(130,157,178)
dark=(36,51,68)
bright=(211,224,224)
brass=(200,107,38)


def render(tier):
    tint=[(48,208,245),(75,236,167),(255,161,46)][tier-1]
    y,x=np.mgrid[0:H,0:W]/S
    g=np.exp(-((x-91)/69)**2-((y-41)/34)**2)
    sky=np.array([5,12,21])+np.dstack([g*16,g*34,g*48])
    sky+=((x+y*1.3)%11<.25)[:,:,None]*4
    sky+=np.random.default_rng(213).normal(0,1,(H,W,1))
    im=Image.fromarray(np.uint8(np.clip(sky,0,255)))
    draw=ImageDraw.Draw(im)
    faces=[]
    def pos(axial,r,a):
        return axial*u+r*(cosine(a)*v+sine(a)*w)
    def face(vertices,color,glow=False):
        n=np.cross(vertices[1]-vertices[0],vertices[-1]-vertices[0])
        n=n/max(np.linalg.norm(n),1e-9)
        if n[2]<0: n=-n
        diffuse=max(0,n@light)
        gloss=abs(n@halfway)**26
        rim=(1-abs(n[2]))**3
        rgb=(np.array(color)*(.30+.86*diffuse+rim*.24)+gloss*125+rim*np.array([3,26,35]))
        if glow: rgb=np.array(color)*(.92+diffuse*.33)+[23,26,28]
        points=[((90+p[0])*S,(44-p[1])*S) for p in vertices]
        faces.append((np.mean([p[2] for p in vertices]),points,tuple(np.uint8(np.clip(rgb,0,255))),glow))
    def sleeve(a,b,r,color,bevel=1,glow=False,r2=None,n=36):
        r2=r if r2 is None else r2
        profile=[(a,r-bevel),(a+bevel,r),(b-bevel,r2),(b,r2-bevel)]
        for (x0,r0),(x1,r1) in zip(profile,profile[1:]):
            if x1<=x0: continue
            for j in range(n):
                aa=j*2*math.pi/n;ab=(j+1)*2*math.pi/n
                if sine((aa+ab)/2)<-.02 and r1>=r0: continue
                face([pos(x0,r0,aa),pos(x0,r0,ab),pos(x1,r1,ab),pos(x1,r1,aa)],color,glow)
    def cap(x,r0,r1,col,glow=False):
        for j in range(40):
            a0,a1=j*math.pi/20,(j+1)*math.pi/20
            face([pos(x,r0,a0),pos(x,r1,a0),pos(x,r1,a1),pos(x,r0,a1)],col,glow)
    def plate(a,b,r,h,span,col,az,glow=False):
        # Bevelled plate on a cylinder, two side walls and a leading edge.
        start,end=az-span,az+span
        q=[pos(a,r,start),pos(a,r,end),pos(b,r,end),pos(b,r,start)]
        top=[pos(a+2,r+h,start),pos(a+2,r+h,end),pos(b-1,r+h,end),pos(b-1,r+h,start)]
        for k in range(4):face([q[k-1],q[k],top[k],top[k-1]],col,glow)
        face(top,col,glow)
    for x0 in range(-70,65,5): sleeve(x0,x0+5,11,dark,.15)
    sleeve(-68,-47,13,steel,1,False,18)
    sleeve(-69,-65,14,bright,.8)
    sleeve(-65,-62,13.5,tint,.4,True)
    for x0 in [-61,-56,-51]: sleeve(x0,x0+3,16.5,dark,.65)
    sleeve(-47,-25,18,steel,2)
    sleeve(-48,-44,19,bright,.7)
    sleeve(-28,-24,19,dark,.6)
    for j in range(5):
        plate(-44,-29,18,3,.215,brass if j==1 else steel,j*math.pi/4)
    sleeve(-24,15,14,dark,1)
    for j in range(7):
        x0=-23+j*5.35
        sleeve(x0,x0+3.6,16,steel if j%2==0 else dark,.6)
    for j in range(tier):
        start=-9+(j-(tier-1)/2)*11
        sleeve(start-3,start+6,20,dark,1)
        sleeve(start-1,start+3,20.6,tint,.55,True)
        sleeve(start+3,start+5,20.6,bright,.34)
    sleeve(14,49,20,steel,2)
    sleeve(15,19,21,bright,.8)
    for j in range(5):
        az=math.pi/4*j
        plate(19,48,19.8,3.6,.29,bright if j in (0,2) else dark,az)
        plate(22,44,24,1.25,.10,tint if j in (1,3) else dark,az,j in (1,3))
        if j==2:
            for i in range(3): plate(25+i*5,29+i*5,25,1,.13,dark,az)
    sleeve(48,53,20.5,dark,1)
    sleeve(52,56,19,tint,.7,True)
    sleeve(56,67,21,steel,1,False,15)
    sleeve(65,69,15,bright,.6)
    cap(69,10,15,steel)
    cap(69.2,7,10,dark)
    cap(69.4,5,7,tint,True)
    cap(69.5,0,5,bright,True)
    emission=Image.new("RGB",im.size)
    glow=ImageDraw.Draw(emission)
    for _,points,col,emissive in sorted(faces,key=lambda f:f[0]):
        draw.polygon(points,col)
        glow.polygon(points,fill=col if emissive else (0,0,0))
    for radius,gain in [(2.6,.49),(6,.41)]:
        im=ImageChops.add(im,emission.filter(ImageFilter.GaussianBlur(S*radius)).point(lambda x:int(gain*x)))
    draw=ImageDraw.Draw(im)
    for pad,col,stroke in [(0,(6,13,22),2),(1,(97,137,158),1),(2,(20,40,57),.6)]:
        draw.rounded_rectangle((pad*S,pad*S,W-1-pad*S,H-1-pad*S),radius=4*S,outline=col,width=round(stroke*S))
    for j in range(tier):
        x=9+j*9
        draw.polygon([(x*S,20*S),((x+4)*S,8*S),((x+10)*S,8*S),((x+6)*S,20*S)],fill=tint)
    for j in range(3):
        x=151+j*6
        draw.line((x*S,79*S,(x+2)*S,75*S),fill=(74,112,129),width=2*S)
    return im.resize((180,88),Image.Resampling.LANCZOS)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--preview",type=Path)
    args=parser.parse_args()
    strip=Image.new("RGB",(3*188+8,104),(4,10,19))
    for tier in (1,2,3):
        item=render(tier)
        item.save(OUT/f"ram_{tier}.png",optimize=True)
        strip.paste(item,((tier-1)*188+8,8))
    if args.preview: strip.save(args.preview)
