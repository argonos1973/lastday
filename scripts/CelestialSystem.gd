extends RefCounted
## One observer, +X east, -Z north. No renderer, network or host time zone
## involved: a UTC instant gives the same sky on the server and every client.

const LAT := deg_to_rad(GameConst.WORLD_LATITUDE)
const LON := deg_to_rad(GameConst.WORLD_LONGITUDE)
const J2000 := 946728000.0
const AU_KM := 149597871.0
const MOON_KM := 1737.4
const EARTH_KM := 6378.137
const ECCENTRICITY_SQ := .00669438

var sun_altitude := 0.0
var sun_direction := Vector3.UP
var moon_direction := Vector3.DOWN
var moon_radius := 0.0
var moon_frame := Basis.IDENTITY
var moon_light := Vector3.ZERO
var illumination := 0.0
var waxing := false
var sky_to_j2000 := Basis.IDENTITY

# Mainland Spain: the EU switches at 01:00 UTC on the last Sunday.
static func utc_offset(unix: float) -> int:
	var d := Time.get_datetime_dict_from_unix_time(int(unix))
	if d.month == 3 or d.month == 10:
		var switched: bool = d.day-d.weekday >= 25 and (d.weekday != 0 or d.hour >= 1)
		return 7200 if switched == (d.month == 3) else 3600
	return 7200 if d.month > 3 and d.month < 10 else 3600

static func _rad(degrees: float) -> float:
	return deg_to_rad(fposmod(degrees,360.0))

static func _sidereal(unix: float) -> float:
	return _rad(280.46061837 + 360.98564736629 * ((unix-J2000)/86400.0)) + LON

static func _equator(unix: float) -> Basis:
	var lst := _sidereal(unix)
	return Basis(Vector3(-sin(lst),cos(LAT)*cos(lst),sin(LAT)*cos(lst)),
		Vector3(cos(lst),cos(LAT)*sin(lst),sin(LAT)*sin(lst)),
		Vector3(0,sin(LAT),-cos(LAT)))

static func _obliquity(t: float) -> float:
	return deg_to_rad(23.439291 - .0130042*t)

static func _sun_longitude(t: float) -> float:
	var m := _rad(357.52911 + 35999.05029*t)
	return _rad(280.46646 + 36000.76983*t + (1.914602-.004817*t)*sin(m)
		+ .019993*sin(2*m) + .000289*sin(3*m) - .00569)

static func _half_day(decl: float, altitude: float) -> float:
	var cos_h := (sin(deg_to_rad(altitude))-sin(LAT)*sin(decl))/(cos(LAT)*cos(decl))
	return rad_to_deg(acos(clampf(cos_h,-1,1)))/15.0

## Local calendar date represented as midnight on a UTC calendar. Compute
## the offset at noon, not at midnight before a summer-time change.
static func solar_day(date: float) -> Dictionary:
	var noon_utc := date+43200.0
	var t := (noon_utc-J2000)/3155760000.0
	var lon := _sun_longitude(t)
	var ra := atan2(sin(lon)*cos(_obliquity(t)),cos(lon))
	var decl := asin(sin(lon)*sin(_obliquity(t)))
	var noon := 12.0 + utc_offset(noon_utc)/3600.0 - rad_to_deg(wrapf(_sidereal(noon_utc)-ra,-PI,PI))/15.0
	# Standard upper-limb sunrise/set, including atmospheric refraction.
	var horizon := _half_day(decl,-.833)
	var civil := _half_day(decl,-6)
	var daylight := _half_day(decl,6)
	return {"noon":noon, "rise":noon-horizon, "set":noon+horizon,
		"dawn":noon-civil, "morning":noon-daylight, "dusk":noon+daylight, "night":noon+civil}

# Largest periodic terms of Meeus, Astronomical Algorithms, tables 47.A/B.
# A uniform synodic month can be hours off even near first/last quarter.
static func _lunar_orbit(t: float) -> Vector3:
	var l := _rad(218.3164477 + 481267.881234*t - .001579*t*t)
	var d := _rad(297.8501921 + 445267.111403*t - .001882*t*t)
	var m := _rad(357.5291092 + 35999.050291*t)
	var a := _rad(134.9633964 + 477198.867506*t + .008741*t*t)
	var f := _rad(93.272095 + 483202.017524*t - .003654*t*t)
	var lon := l + deg_to_rad(
		6.288774*sin(a) + 1.274027*sin(2*d-a) + .658314*sin(2*d) + .213618*sin(2*a)
		- .185116*sin(m) - .114332*sin(2*f) + .058793*sin(2*d-2*a) + .057066*sin(2*d-m-a)
		+ .053322*sin(2*d+a) + .045758*sin(2*d-m) - .040923*sin(m-a) - .03472*sin(d)
		- .030383*sin(m+a) + .015327*sin(2*d-2*f) - .012528*sin(a+2*f) + .01098*sin(a-2*f)
		+ .010675*sin(4*d-a) + .010034*sin(3*a) + .008548*sin(4*d-2*a) - .007888*sin(2*d+m)
		- .006766*sin(2*d+m-a) - .005163*sin(d-a) + .004987*sin(d+m) + .004036*sin(2*d-m+a))
	var lat := deg_to_rad(
		5.128122*sin(f) + .280602*sin(a+f) + .277693*sin(a-f) + .173237*sin(2*d-f)
		+ .055413*sin(2*d-a+f) + .046271*sin(2*d-a-f) + .032573*sin(2*d+f)
		+ .017198*sin(2*a+f) + .009266*sin(2*d+a-f) + .008822*sin(2*a-f)
		+ .008216*sin(2*d-m-f) + .004324*sin(2*d-2*a-f) + .0042*sin(2*d+a+f))
	var km := 385000.56 - 20905*cos(a) - 3699*cos(2*d-a) - 2956*cos(2*d) - 570*cos(2*a) \
		+ 246*cos(2*a-2*d) - 205*cos(m-2*d) - 171*cos(a+2*d) - 152*cos(a+m-2*d)
	return Vector3(lon,lat,km)

static func _refracted(dir: Vector3) -> Vector3:
	var h := rad_to_deg(asin(clampf(dir.y,-1,1)))
	if h < -2.0 or h > 89.0:
		return dir
	# Standard atmosphere, taper the correction below the visible horizon.
	var bend := 1.02 / (60.0*tan(deg_to_rad(h+10.3/(h+5.11))))
	return dir.rotated(dir.cross(Vector3.UP).normalized(),deg_to_rad(bend*smoothstep(-2,-1,h)))

func update(unix: float) -> void:
	# Earth rotates in UT; the orbital arguments are in terrestrial time.
	var t := (unix-J2000+69.184)/3155760000.0
	var equator := _equator(unix)
	var ecliptic := equator * Basis(Vector3.RIGHT,_obliquity(t))
	var sun_lon := _sun_longitude(t)
	var solar := ecliptic * Vector3(cos(sun_lon),sin(sun_lon),0)
	sun_altitude = rad_to_deg(asin(solar.y))
	sun_direction = _refracted(solar)

	var orbit := _lunar_orbit(t)
	var moon := ecliptic * Vector3(cos(orbit.x)*cos(orbit.y),sin(orbit.x)*cos(orbit.y),sin(orbit.y))
	var to_sun := (solar*AU_KM-moon*orbit.z).normalized()
	illumination = clampf((1.0-moon.dot(to_sun))*.5,0,1)
	waxing = fposmod(orbit.x-sun_lon,TAU) < PI
	# WGS84 geocentre -> observer. Lunar parallax can shift a rise or set
	# by almost a degree; the Sun's is negligible.
	var prime := EARTH_KM / sqrt(1.0-ECCENTRICITY_SQ*sin(LAT)*sin(LAT))
	var observer := Vector3(0,EARTH_KM*EARTH_KM/prime,prime*ECCENTRICITY_SQ*sin(LAT)*cos(LAT))
	var relative := moon*orbit.z-observer
	moon_direction = _refracted(relative.normalized())
	moon_radius = asin(MOON_KM/relative.length())

	# Orient lunar north in the view, then project the sunlight into this
	# frame. The illuminated limb follows the Sun, not screen X.
	var node := _rad(125.04455-1934.13626*t)
	var pole := ecliptic * Vector3(-sin(node)*.02692,cos(node)*.02692,.99964)
	moon_frame = Basis.looking_at(moon_direction,pole)
	var local := moon_frame.transposed()*to_sun
	var limb := Vector2(local.x,local.y).normalized()
	var phase_cos := 2.0*illumination-1.0
	limb *= sqrt(maxf(0,1.0-phase_cos*phase_cos))
	moon_light = Vector3(limb.x,limb.y,phase_cos)

	# The stellar atlas is fixed at epoch J2000, not the equinox of date.
	var precession := Basis(Vector3.BACK,deg_to_rad(.640616*t+.000304*t*t)) \
		* Basis(Vector3.UP,deg_to_rad(-.556753*t+.000119*t*t)) \
		* Basis(Vector3.BACK,deg_to_rad(.640616*t+.000084*t*t))
	sky_to_j2000 = (equator*precession).transposed()
