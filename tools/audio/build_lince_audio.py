"""Build the original mono effects for the Lince vehicles, without recordings."""
from array import array
from math import exp, pi, sin
from pathlib import Path
from random import Random
import wave

OUT = Path(__file__).resolve().parents[2] / "assets/audio"
RATE = 24000
RNG = Random(741)


def save(name, data):
    mean = sum(data) / len(data)
    level = 26700 / max(abs(v-mean) for v in data)
    pcm = array("h", (round((v-mean)*level) for v in data))
    with wave.open(str(OUT / (name+".wav")), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", ""))
        out.writeframes(pcm.tobytes())


def diesel():
    # Integer harmonics and a crossfaded exhaust bed give a seamless idle.
    n = RATE*3
    rumble = 0
    noise = []
    for i in range(n+RATE):
        rumble = .94*rumble + RNG.uniform(-.16, .16)
        noise.append(rumble)
    data = []
    for i in range(n):
        t = i*2*pi/RATE
        a = max(0, 1-i/RATE)
        bed = noise[i]*(1-a) + noise[i+n if a else i]*a
        phase = 46*t+.14*sin(2*t)+.074*sin(7*t)
        pulse = .52*sin(phase)+.32*sin(2*phase+.4)+.17*sin(3*phase)+.094*sin(5*phase)
        data.append((1+.12*sin(23*t))*pulse + bed*(.44+.28*sin(phase)))
    save("humvee_engine", data)


def cannon():
    data = []
    rumble = 0
    for i in range(RATE//2):
        t = i/RATE
        snap = RNG.uniform(-1, 1)
        rumble = rumble*.88+.17*snap
        thud = sin(2*pi*72*t+5*(1-exp(-t*64)))
        value = snap*exp(-110*t)+1.2*rumble*exp(-8*t)+.87*thud*exp(-19*t)
        if t > .091:
            value += data[i-round(.091*RATE)]*.22
        data.append(value*min(1, i/12, (.5-t)*55))
    save("apache_cannon", data)


def explosion():
    # The impulse and secondary fuel ignition are common to all wrecks.
    data = []
    low = mid = grit = 0
    for i in range(round(RATE*2.05)):
        t = i / RATE
        white = RNG.uniform(-1, 1)
        mid += .16*(white-mid)
        low += .024*(mid-low)
        grit += .004*(white-grit)
        wave = sin(2*pi*(39*t + 1.42*(1-exp(-t*48))))
        body = (wave*.62 + low*4.3)*exp(-t*6.7)
        crack = (.72*white + .9*mid)*exp(-t*98)
        tail = (mid+low*2.4)*(.66+abs(grit)*7)*exp(-t*3.4)
        ignition = max(0, t-.077)
        roll = (mid*.29 + low*3.6 + grit*1.42)*min(1, ignition*52)*exp(-2.7*ignition)
        v = crack + body + tail + roll
        for lag, gain in [(.109, .22), (.183, .15), (.311, .08), (.437, .065)]:
            if t >= lag:
                v += gain*data[i-round(RATE*lag)]
        data.append(v*min(1, i/7, (2.05-t)*16))
    # Over water the debris falls into the sea, not onto a hard surface.
    save("ship_blast", data)
    for _ in range(31):
        start = int(RNG.uniform(.28, 1.61)*RATE)
        freq = RNG.uniform(735, 3280)
        gain = RNG.uniform(.017, .06)
        for j in range(RATE//11):
            t = j/RATE
            data[start+j] += gain*exp(-70*t)*(sin(2*pi*freq*t)+RNG.uniform(-.77, .77))
    save("vehicle_blast", data)


def impact(water):
    data = []
    mid = low = 0
    length = 1.24 if water else .86
    for i in range(round(RATE*length)):
        t = i/RATE
        w = RNG.uniform(-1, 1)
        mid += .31*(w-mid)
        low += .037*(mid-low)
        pulse = sin(2*pi*67*t+3.7*(1-exp(-92*t)))
        v = (pulse*.69 + 2.4*low)*exp(-17*t)
        if water:
            # Slower hiss of falling spray behind the supersonic entry.
            rain = min(1, 14*t)*exp(-2.7*t)
            v += .61*mid*exp(-31*t) + (.12*w+.45*mid+1.4*low)*rain
        else:
            v += (w*.8+mid)*exp(-96*t)+(mid*.59+low*2.2)*exp(-7*t)
            if t > .085:
                v += .21*data[i-round(RATE*.085)]
        data.append(v*min(1, i/6, (length-t)*24))
    save("shell_water" if water else "shell_impact", data)


if __name__ == "__main__":
    diesel()
    cannon()
    explosion()
    impact(False)
    impact(True)
