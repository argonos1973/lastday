extends SceneTree

## Run headless for the ephemeris and clock, with a renderer to test pixels.
## Reference positions: PyEphem, 40 N 3.7 W at sea level, timestamps in UTC.
const World = preload("res://tools/debug/ServerWorldRegression.gd").World
const Weather = preload("res://scripts/WeatherConditions.gd")

var _failures := 0
var day: DayNightCycle
var material: ShaderMaterial

func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: ", msg)
	else:
		_failures += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	call_deferred("run")

func _at(utc: String, cloud := 0.0) -> void:
	day._sync_clock(Time.get_unix_time_from_datetime_string(utc))
	day.weather_cloud_cover = cloud
	if material != null:
		material.set_shader_parameter("small_cloud_cover",cloud)
		material.set_shader_parameter("large_cloud_cover",cloud)
	day._update_lighting()

func _direction(alt: float, az: float) -> Vector3:
	var h := deg_to_rad(alt)
	var a := deg_to_rad(az)
	return Vector3(cos(h)*sin(a),sin(h),-cos(h)*cos(a))

func _clock() -> void:
	_at("2026-12-30T18:32:00")
	var c := day.sky_position
	check(day.get_hour_text()=="19:32" and day.is_night() and day.get_phase()=="night"
		and day.get_day_amount()==0 and (not day.sun or day.sun.light_energy==0), "19:32 CET is night, not artificial winter dusk")
	check(absf(day._sunrise-8.604)<.025 and absf(day._sunset-17.974)<.025
		and absf(GameConst.NIGHT_START-18.481)<.025, "Winter sunrise, sunset and end of civil twilight")
	check(c.sun_direction.angle_to(_direction(-17.30,253.99))<deg_to_rad(.1)
		and c.moon_direction.angle_to(_direction(-56.94,12.46))<deg_to_rad(.1), "Sun and Moon use the same observer")
	check(absf(c.illumination-.5033)<.002 and not c.waxing and day.moonlight==0
		and day.moon_visibility==0 and day.star_visibility>.9,
		"Last quarter below the horizon neither draws nor lights the ground")
	var ra := deg_to_rad(2.5303*15.0)
	var dec := deg_to_rad(89.2641)
	var pole := c.sky_to_j2000.transposed()*Vector3(cos(ra)*cos(dec),sin(ra)*cos(dec),sin(dec))
	check(pole.angle_to(_direction(40.53,.45))<deg_to_rad(.12), "J2000 Polaris above the northern horizon")
	_at("2026-12-30T16:58:00")
	check(day.get_phase()=="dusk" and not day.is_night() and day.get_day_amount()<.5,"Dusk at the actual sunset")
	_at("2026-06-21T20:00:00")
	check(day.get_hour_text()=="22:00" and absf(day._sunrise-6.769)<.025 and absf(day._sunset-21.785)<.025
		and day.get_phase()=="dusk","Summer solstice, CEST")
	for pair in [["2027-03-28T00:59:00","01:59"],["2027-03-28T01:00:00","03:00"],
			["2027-10-31T00:59:00","02:59"],["2027-10-31T01:00:00","02:00"]]:
		_at(pair[0])
		check(day.get_hour_text()==pair[1], "Madrid clock at "+pair[0])
	_at("2026-12-30T22:59:00")
	var old_date := day._civil_date
	_at("2026-12-30T23:00:00")
	check(day._civil_date-old_date==86400 and day.get_hour_text()=="00:00", "Recalculate the date at local midnight")

func _phases() -> void:
	var c := day.sky_position
	for sample in [["2000-01-06T18:14:00",0.0],["2000-01-14T13:35:00",.5014],
			["2000-01-21T04:40:00",1.0],["2026-12-30T18:59:26",.5013],
			["2027-01-07T20:24:00",.0006],["2027-01-11T18:23:00",.1327],
			["2027-01-19T19:10:00",.8914],["2027-01-26T03:35:00",.8240]]:
		_at(sample[0])
		check(absf(c.illumination-sample[1])<.002 and c.moon_direction.is_normalized()
			and c.moon_light.is_normalized(), "Illumination %.4f at %s UTC" % [c.illumination,sample[0]])
	_at("2026-12-31T00:43:00")
	check(day.moon_visibility==0,"Before moonrise: hidden")
	_at("2026-12-31T00:46:00")
	check(day.moon_visibility>0 and day.moon_visibility<1 and day.moonlight==0,"Refraction and parallax: first limb at the horizon")
	_at("2026-12-31T04:30:00")
	check(c.moon_direction.angle_to(_direction(33.42,145.88))<deg_to_rad(.1)
		and absf(rad_to_deg(2*c.moon_radius)-.520)<.003 and not c.waxing and c.moon_light.x<0,
		"Waning phase, actual azimuth, altitude and angular size")
	var quarter := day.moonlight
	_at("2027-01-15T20:34:00")
	check(c.waxing and c.moon_light.x>0 and day.moonlight>0,"Waxing Moon illuminated on the other side")
	_at("2026-12-23T19:05:00")
	check(quarter>0 and day.moonlight>quarter*4 and (not day.sun or day.sun.basis.z.dot(c.moon_direction)>.999),
		"Full Moon lights scenery from its true direction")
	var cover: float = Weather.from_observation(3,0,0,.74).cloud
	_at("2026-12-23T19:05:00",cover)
	check(Weather.from_observation(3,0,0).cloud>.85 and is_equal_approx(cover,.74)
		and day.moon_visibility>0 and day.star_visibility>0,
		"Measured broken cloud leaves gaps despite WMO code 3")
	_at("2026-12-23T19:05:00",1.0)
	check(day.moonlight==0 and day.moon_visibility==0 and day.star_visibility==0, "Overcast blocks both sky and ground light")
	check(Weather.from_observation(61,2,0,.30).cloud>=.75 and Weather.from_observation(0,0,0,.05).cloud<.2,
		"Rain keeps a cloud floor and clear nights stay clear")

func _pixels(world: World) -> void:
	var camera := Camera3D.new()
	camera.fov = 1.45
	world.add_child(camera)
	camera.make_current()
	for sample in [["2026-12-23T19:05:00",0,1.0],["2026-12-31T04:30:00",0,.46],
			["2027-01-15T20:34:00",0,.50],["2027-01-11T18:23:00",0,.13],
			["2026-12-23T19:05:00",1,0.0]]:
		_at(sample[0],sample[1])
		camera.look_at(day.sky_position.moon_direction)
		for frame in 4: await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var center := Vector2(image.get_size())*.5
		var radius := center.y*tan(day.sky_position.moon_radius)/tan(deg_to_rad(camera.fov*.5))
		var bright := 0
		var total := 0
		for x in range(-50,51):
			for y in range(-50,51):
				var uv := Vector2(x,y)/50.0
				if uv.length_squared()>1: continue
				var pixel := Vector2i(center+uv*radius)
				bright += int(image.get_pixelv(pixel).g>.4)
				total += 1
		var amount := float(bright)/total
		check(absf(amount-sample[2])<.04,"Disc drawn by the sky shader: %.2f expected %.2f" % [amount,sample[2]])
	await _constellations(camera)

# Apparent altitude and azimuth from PyEphem, not projections from the game's
# matrix. This also catches a flipped atlas or excessive mip blur at the pole.
func _constellations(camera: Camera3D) -> void:
	var winter := "2026-12-30T20:18:00"
	var later := "2026-12-30T23:18:00"
	var summer := "2026-06-20T22:30:00"
	var orion := [["Betelgeuse",35.51,113.04],["Rigel",29.96,134.20],["Mintaka",33.71,124.54],
		["Alnilam",32.35,124.25],["Alnitak",31.05,123.78],["Sirius",9.57,121.44]]
	for field in [[winter,30,121,63,orion],
			[winter,35,0,61,[["Polaris",40.63,.10],["Dubhe",20.52,24.17],["Merak",16.63,28.06]]],
			[winter,63,332,40,[["Caph",59.69,322.07],["Schedar",64.57,320.88],["Gamma Cas",63.92,331.55],
				["Ruchbah",66.71,337.04],["Segin",65.33,348.37]]],
			[later,45,181,50,[["Rigel",41.50,188.26],["Alnilam",48.82,181.22],["Sirius",31.26,161.59]]],
			[summer,47,83,60,[["Vega",61.96,80.51],["Deneb",41.48,60.11],["Altair",32.24,106.80]]],
			[summer,20,170,42,[["Antares",23.39,175.30],["Shaula",10.60,163.17]]],
			[winter,30,121,63,orion,true]]:
		var overcast: bool = field.size()>5
		_at(field[0],1.0 if overcast else 0.0)
		camera.look_at(_direction(field[1],field[2]))
		camera.fov = field[3]
		for frame in 4: await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var area := Rect2i(Vector2i.ZERO,image.get_size())
		# The viewport image excludes any letterboxing around the game window.
		var scale := Vector2(image.get_size())/root.get_visible_rect().size
		for star in field[4]:
			var center := Vector2i(scale*camera.unproject_position(_direction(star[1],star[2])))
			var peak := 0.0
			for x in range(-2,3):
				for y in range(-2,3):
					var p := center+Vector2i(x,y)
					if area.has_point(p):
						peak = maxf(peak,image.get_pixelv(p).get_luminance())
			check(area.has_point(center) and (peak<.15 if overcast else peak>.30),
				"%s %s at %s UTC (peak %.2f)" % [star[0],"behind cloud" if overcast else "visible",field[0],peak])

func run() -> void:
	var world := World.new()
	root.add_child(world)
	if DisplayServer.get_name()=="headless":
		day = DayNightCycle.new()
		world.add_child(day)
	else:
		world._create_environment()
		world._create_day_night()
		day = world.day_cycle
		material = day.world_environment.environment.sky.sky_material
	day.set_process(false)
	check(day.sky_position.illumination>=0 and day.sky_position.illumination<=1,"Current phase is in range")
	_clock()
	_phases()
	if material != null:
		await _pixels(world)
	else:
		check(not day.sun and not day.world_environment
			and not ResourceLoader.has_cached("res://assets/textures/sky/stars_j2000.webp")
			and not ResourceLoader.has_cached("res://assets/textures/sky/lroc_near_side.webp"),
			"World clock runs without visuals or cached sky textures")
	world.free()
	print("RESULT: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(0 if _failures == 0 else 1)
