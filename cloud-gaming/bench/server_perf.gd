extends "res://tools/debug/ServerWorldRegression.gd"
## Measure the extra wall time on a reporting tick in the real headless tree.
## No socket, save, bot services or clock advancement.

func run() -> void:
	var world := await generate_world()
	world.survivor_bot_mgr = null
	var costs: Array[int] = []
	for sample in range(13):
		var start := Time.get_ticks_usec()
		world._perf_started_usec = start
		world._process(0.0)
		var middle := Time.get_ticks_usec()
		world._perf_started_usec = middle - 10000001
		world._process(0.0)
		var end := Time.get_ticks_usec()
		if sample > 0:
			costs.append((end - middle) - (middle - start))
	costs.sort()
	print("SERVER_PERF nodes=", get_node_count(), " extra_usec=", costs)
	world.free()
	quit()
