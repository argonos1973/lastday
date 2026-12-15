"""Aurora's fair lines in metres, shared by the shell, deck and hardware."""
import math

STERN, BOW = -7.45, 7.55
SECTIONS = 96


def station(z):
    return max(0., min(1., (z - STERN) / (BOW - STERN)))


# Keep the walkable outline in LargeSailboat.gd in step with these functions.
# Unlike easing between stations, this does not flatten the run at each knot.
def hull_beam(z):
    t = station(z)
    return 2.21 - (t - .38)**2 * (2.90 + 2.76*t**5)


def hull_sheer(z):
    t = station(z)
    return 1.59 + (t - .40)**2 * (.68 + .76*t)


def keel_y(z):
    t = station(z)
    if t < .46:
        return -.53 + .58*((.46 - t)/.46)**2
    u = (t - .46)/.54
    return -.53 + .30*u*u + .85*u**8


def hull_x(y, z):
    bottom = keel_y(z)
    f = max(0., min(1., (y-bottom)/(hull_sheer(z)-bottom))) ** (1/1.05)
    return hull_beam(z) * math.sin(f * math.pi * .5)**.82


def shell_point(side, y, z):
    # Rake the forefoot back under the stem, leaving the deck edge untouched.
    height = (y-keel_y(z))/(hull_sheer(z)-keel_y(z))
    rake = .42 * max(0., (station(z)-.85)/.15)**2 * (1.-height)
    return side*hull_x(y, z), y, z-rake
