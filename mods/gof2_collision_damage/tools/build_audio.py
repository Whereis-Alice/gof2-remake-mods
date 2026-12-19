"""Render original mono sources. Requires NumPy and ffmpeg with libvorbis.
Optional --preview PATH.mp3 makes an audition from the actual decoded OGGs.
"""
import argparse
from pathlib import Path
import subprocess
import numpy as np

SR = 48000
TAU = 2*np.pi
FX = Path(__file__).resolve().parents[1]/"fx"
rng = np.random.default_rng(44102)


def timeline(seconds):
    return np.arange(round(SR*seconds))/SR


def colored(t, lo, hi, slope=0):
    f = np.fft.rfftfreq(len(t), 1/SR)
    spectrum = np.fft.rfft(rng.standard_normal(len(t)))
    spectrum *= (np.maximum(f, 1)/max(lo, 1))**slope
    spectrum *= (1-np.exp(-(f/lo)**4))*np.exp(-(f/hi)**4)
    x = np.fft.irfft(spectrum, n=len(t))
    return x/np.std(x)


def band(t, hz, width):
    f = np.fft.rfftfreq(len(t), 1/SR)
    noise = np.fft.rfft(rng.standard_normal(len(t)))
    x = np.fft.irfft(noise*np.exp(-0.5*((f-hz)/width)**2), n=len(t))
    return x/np.std(x)


def pulse(t, duration, attack=.002):
    z = np.maximum(0,t)
    return (1-np.exp(-z/attack))*np.exp(-z/duration)


def drop(t, base, extra, decay):
    x = np.maximum(t, 0)
    return np.sin(TAU*(base*x+extra*decay*(1-np.exp(-x/decay))))


def modes(t, tones, damping, detune=1.0):
    y = np.zeros_like(t)
    for i, (freq, amp) in enumerate(tones):
        dt = (0 if not i else rng.uniform(.0003,.0038))
        y += amp*drop(t-dt, freq*detune, freq*.018, .032)*pulse(t-dt, damping/(1+i*.18),.00085)
    return y


def prime():
    # Relay closes, opposing capacitor windings climb a fifth.
    t = timeline(.493)
    u = t/t[-1]
    y = .38*colored(t,1200,5900)*pulse(t,.012,.0006)
    y += modes(t,[(391,.43),(695,.31),(1721,.19),(3200,.06)],.051)
    for k, volume in [(1,.36),(1.502,.18),(2.001,.09)]:
        phase = k*(132*t+210*t*t+460*t**3)
        y += volume*np.sin(TAU*phase+2.3*np.sin(TAU*42*t)*(1-u))*(u**.52)*np.sin(np.pi*u)**.46
    y += .24*band(t,1970,830)*u**1.7 + .29*band(t,161,63)*u
    y += .23*drop(t,76,37,.08)*np.sin(np.pi*u)
    y += .15*colored(t,300,950)*pulse(t-.37,.075)
    return y


def ignite():
    t = timeline(1.03)
    y = .95*drop(t,62,143,.045)*pulse(t,.195,.0015)
    y += .48*drop(t-.024,93,62,.12)*pulse(t-.024,.198)
    y += .42*band(t,221,95)*pulse(t,.21,.015)
    y += .40*colored(t,540,5200,-.43)*pulse(t,.109,.001)
    y += .30*colored(t,170,1900,-.45)*pulse(t-.017,.19,.036)
    y += .14*drop(t,319,530,.083)*pulse(t,.10,.008)
    for d in [.031,.060,.103]:
        y += .055*band(t,1250,350)*pulse(t-d,.12)
    return y


def burn():
    # All oscillators complete integer cycles. FFT-filtered noise is
    # periodic as well. The single source is pitch-shifted with thrust.
    t = timeline(2.5)
    a = TAU*t/2.5
    y = .30*np.sin(a*174+.31*np.sin(6*a))+.15*np.sin(a*348+.26*np.sin(4*a))
    y += .09*np.sin(a*523+.19*np.sin(5*a)) + .05*np.sin(a*874+.4*np.sin(7*a))
    y += .22*colored(t,46,225,-.24) + .16*colored(t,165,1480,-.55)
    y += .043*band(t,1830,350) + .032*band(t,3160,1100)
    return y*(.9+.047*np.sin(3*a)+.047*np.cos(9*a))


def vent():
    t = timeline(.73)
    y = .47*drop(t,84,352,.079)*pulse(t,.142)
    y += .28*drop(t,125,540,.087)*pulse(t,.093)
    y += .43*colored(t,450,2700,-.2)*pulse(t,.13,.015)
    y += .32*band(t,98,51)*pulse(t,.16)
    y += modes(t-.089,[(292,.16),(751,.08),(1920,.046)],.049)
    return y


def shield():
    # Elastic electrical snap, a dissonant, glassy ring, no metal crunch.
    t = timeline(.98)
    y = .79*drop(t,94,520,.029)*pulse(t,.152,.0008)
    y += .57*band(t,130,43)*pulse(t,.112,.006)
    y += (.37*colored(t,810,8500,-.4)+.31*band(t,2130,460))*pulse(t,.052,.00042)
    phase = TAU*(354*t+108*.088*(1-np.exp(-t/.088)))
    y += (.31*np.sin(phase+1.6*np.sin(1.47*phase)*np.exp(-25*t))+
          .20*np.sin(phase*1.502)+.10*np.sin(phase*2.982))*pulse(t,.21,.003)
    for delay in [.019,.042,.069,.093]:
        y += .13*colored(t,2200,7800,-.5)*pulse(t-delay,.014,.001)
    return y


def armor():
    # Two impacts on a hollow metal plate with inharmonic partials.
    t = timeline(1.12)
    y = .91*drop(t,65,228,.021)*pulse(t,.135,.0006)
    y += .66*band(t,157,86)*pulse(t,.135,.002)
    y += .71*colored(t,510,6250,-.52)*pulse(t,.037,.00035)
    tones = [(181,.57),(297,.41),(471,.35),(759,.27),(1073,.21),(1798,.24),(2740,.17),(3235,.11)]
    y += modes(t,tones,.245)
    y += .56*modes(t-.048,tones,.16,.867)
    for delay, amplitude in [(.047,.55),(.081,.25),(.147,.16),(.218,.07)]:
        y += amplitude*colored(t,330,3890,-.26)*pulse(t-delay,.033,.00054)
    y += .12*band(t,866,180)*pulse(t-.032,.11,.024)
    return y


def hull():
    # Low buckling, successive ribs failing, short high-frequency debris.
    t = timeline(1.42)
    y = 1.10*drop(t,47,213,.035)*pulse(t,.235,.0011)
    y += .70*band(t,86,46)*pulse(t,.27,.012)
    y += .48*colored(t,95,790,-.42)*pulse(t,.22,.003)
    y += .51*colored(t,790,5800,-.47)*pulse(t,.062,.00035)
    y += .28*drop(t-.026,170,133,.163)*pulse(t-.026,.185)
    tones = [(103,.59),(183,.4),(360,.36),(713,.22),(1458,.19),(2289,.09)]
    for delay, level, pitch in [(0,1,.98),(.053,.82,.73),(.118,.6,.62),(.161,.31,.88),(.288,.24,.7)]:
        y += level*modes(t-delay,tones,.115,pitch)
        y += level*.55*colored(t,270,3550,-.37)*pulse(t-delay,.045,.0004)
    for delay in sorted(rng.uniform(.049,.44,14)):
        y += .23*np.exp(-delay*3.1)*band(t,rng.uniform(1800,5300),640)*pulse(t-delay,.02,.0008)
    return y


def contact_front(name, wave):
    """Cabin impulse that reads above drive rumble on small speakers.

    Each surface has a different onset and reflection pattern. Re-use the
    tail of the physical model, with no random changes to the other clips.
    """
    t = np.arange(len(wave))/SR
    if name == "shield":
        # Fast capacitive arc and a much softer return.
        p = .92*drop(t, 1382, 2410, .019)*pulse(t, .051, .00045)
        p += .52*drop(t-.036, 1847, 981, .024)*pulse(t-.036, .06, .0009)
    else:
        # Short resonances from the strike and the mounting frame. Slower,
        # detuned returns on hull as the internal bulkheads crumple.
        armor_hit = name == "armor"
        echoes = [(0,1,1),(.048,.76,.86)] if armor_hit else [(0,1,1),(.053,.66,.73),(.118,.38,.61)]
        tones = [(689,.56),(1491,.91),(2542,.57),(3901,.3)] if armor_hit else [
            (543,.64),(1281,1.00),(2213,.73),(3157,.56)]
        p = np.zeros_like(wave)
        for delay,level,pitch in echoes:
            u = t-delay
            for i,(hz,amp) in enumerate(tones):
                p += level*amp*drop(u,hz*pitch,hz*.045,.012)*pulse(u,.089/(1+.15*i),.00048)
    return wave + np.std(wave)*1.65*p


def render(name, wave):
    if name in ("shield", "armor", "hull"):
        wave = contact_front(name, wave)
    y = wave - np.mean(wave)
    if name != "burn":
        y *= np.clip(np.arange(len(y))[::-1]/(SR*.041),0,1)
        y *= np.clip(np.arange(len(y))/(SR*.00045),0,1)
    y = np.tanh(y/(np.std(y)*(4 if name=="burn" else 3.2)))
    y *= (.64 if name=="burn" else .84)/np.max(np.abs(y))
    path = FX/(name+".ogg")
    subprocess.run(["ffmpeg","-loglevel","error","-y","-f","f32le","-ac","1","-ar",str(SR),"-i","-",
                    "-c:a","libvorbis","-q:a","6","-fflags","+bitexact",str(path)],
                   input=y.astype("<f4").tobytes(),check=True)
    decoded = subprocess.check_output(["ffmpeg","-loglevel","error","-i",str(path),"-f","f32le","-"])
    x = np.frombuffer(decoded,dtype="<f4")
    print(f"{name:8s} {len(x)/SR:.3f} s  peak {np.max(np.abs(x)):.3f}  rms {20*np.log10(np.std(x)):.1f} dB")
    assert np.max(np.abs(x))<.995 and abs(len(y)-len(x))<=512
    return x


def audition(audio,path,hits_only=False):
    y = np.zeros_like(timeline(5.15 if hits_only else 10.5))
    def place(name,at,gain,duration=None):
        x = audio[name]
        if duration:
            x = np.resize(x,round(duration*SR))
            x *= np.clip(np.arange(len(x))/(SR*.082),0,1)*np.clip(np.arange(len(x))[::-1]/(SR*.03),0,1)
        i = round(at*SR)
        y[i:i+len(x)] += x*gain
    if not hits_only:
        place("prime",.12,.46)
        place("ignite",.62,.60)
        place("burn",.62,.27,2.18)
        place("burn",8.22,.27,1.22)
        place("vent",9.44,.34)
    offset = .12 if hits_only else 2.8
    place("shield",offset,.94)
    place("armor",offset+1.75,.97)
    place("hull",offset+3.59,1.)
    y *= .87/np.max(np.abs(y))
    subprocess.run(["ffmpeg","-loglevel","error","-y","-f","f32le","-ac","1","-ar",str(SR),"-i","-",
                    "-c:a","libmp3lame","-b:a","192k",str(path)],input=y.astype("<f4").tobytes(),check=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--hits",type=Path,help="shield, armor and hull only, decoded from the final OGGs")
    args=parser.parse_args()
    FX.mkdir(exist_ok=True)
    clips={fn.__name__:render(fn.__name__,fn()) for fn in (prime,ignite,burn,vent,shield,armor,hull)}
    if args.preview:
        audition(clips,args.preview)
    if args.hits:
        audition(clips,args.hits,hits_only=True)
