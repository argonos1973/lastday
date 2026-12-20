extends "res://tools/debug/HelicopterNetworkRegression.gd"
## Real RPCs, collision shapes and separate client/server physics worlds.
## Godot --headless --path . --script res://tools/debug/HelicopterHitRegression.gd

const P = preload("res://scripts/PlayerController.gd")

func _exercise() -> void:
	var server := _world("Server", true)
	current_scene = server
	var peer: ENetMultiplayerPeer = server.net.peer
	peer.set_bind_ip("127.0.0.1")
	if not check(peer.create_server(0, 2) == OK, "Dedicated loopback listener"):
		return
	server.multiplayer.multiplayer_peer = peer
	# The original aircraft is out of range. Neither the broad phase nor the
	# projectile contact may default to it when the shooter targets the city.
	var cay := _spawn(server, Aircraft.BOAT_ID, Vector3(-80, .02, -80))
	var host := _spawn(server, Aircraft.CITY_ID)
	var client := _world("Player", false)
	if not await _connect_peer(client, server, peer.host.get_local_port()):
		return
	var id: int = client.net.get_my_id()
	# Live players on the dedicated host use a virtual capsule. Make sure
	# the flight ignores its owner even in the absence of a physics RID.
	server.server_proxies[id].free()
	var proxy := Node3D.new()
	server.add_child(proxy)
	proxy.add_to_group("net_player_proxy")
	proxy.set_meta("peer_id", id)
	server.server_proxies[id] = proxy
	var local := _spawn(client, Aircraft.CITY_ID)
	if not await until(func(): return local.visible, "Client sees the parked aircraft"):
		return
	var start := host.health
	var origin := host.hull_center() + Vector3.BACK * 20.0
	proxy.global_position = origin - Vector3.UP * 1.4
	proxy.set_meta("client_live", true)
	var inv := [{"name": P.RIFLE_NAME, "type": "weapon_rifle", "quantity": 1}]
	var held := {"name": P.M4_NAME, "type": "weapon_rifle", "quantity": 1}
	var ammo := {"magazine": 1, "m4_magazine": 3, "shotgun_magazine": 1}
	var extra := {"rifle_ammo":ammo, "held_item_data":held}
	var net = client.net
	net.sync_player_state.rpc_id(1, id, proxy.position, 0.0, "idle", "", P.RIFLE_NAME, "", false, true)
	net.sync_player_inventory.rpc_id(1, inv, 100.0, 100.0, 100.0, "", "", P.RIFLE_NAME, 0, false, false, 0.0, false, false, extra)
	if not await until(func(): return server.net.players[id].get("held_item") == P.RIFLE_NAME and proxy.has_meta("saved_inventory"), "Equipment arrives through the regular inventory and pose events"):
		return

	client.player._apply_rifle_damage(local, origin, 19.0, Vector3.BACK)
	check(local.health == start and host.health == start, "Predicted impact cannot damage either hull")
	net.player_shot_rifle.rpc_id(1, id+1, origin, Vector3.FORWARD)
	net.player_shot_rifle.rpc_id(1, id, origin + Vector3.FORWARD * 16.0, Vector3.FORWARD)
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.RIGHT)
	await create_timer(.15).timeout
	check(host.health == start and not proxy.has_meta("aircraft_shot_due"), "Wrong identity, invalid origin and off-axis shot are ignored")
	var wall := server._create_invisible_collision_box("Wall", origin + Vector3.FORWARD * 8.0 - Vector3.UP * 2.0, Vector3(6,5,.25))
	await physics_frame
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	if not await until(func(): return proxy.has_meta("aircraft_shot_due"), "Server launched the validated flight"):
		return
	await create_timer(.15).timeout
	check(host.health == start, "World geometry blocks a direct path")
	wall.queue_free()
	await physics_frame
	proxy.remove_meta("aircraft_shot_due")
	var query := PhysicsRayQueryParameters3D.create(origin, host.hull_center(), 5)
	var contact := server.get_world_3d().direct_space_state.intersect_ray(query)
	if not check(contact.get("collider") == host, "Sightline to the aircraft is open"):
		return
	var distance := origin.distance_to(contact.position)

	# The actual shot precedes the deferred inventory sync on the same
	# reliable channel. Changing the item during flight cannot change damage.
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	ammo.magazine = 0
	net.sync_player_inventory.rpc_id(1, inv, 100.0, 100.0, 100.0, "", "", P.RIFLE_NAME, 0, false, false, 0.0, false, false, extra)
	if not await until(func(): return host.health < start and local.health == host.health, "Final round changes both replicas through authoritative state"):
		return
	await create_timer(.12).timeout
	check(absf(start - host.health - P.hull_hit_damage(P.RIFLE_NAME, distance)) < .01, "Two immediate identical messages did not double-count damage")
	var before := host.health
	proxy.remove_meta("aircraft_shot_due")
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	await create_timer(.15).timeout
	check(host.health == before, "Empty magazine cannot create another hit")

	net.sync_player_state.rpc_id(1, id, proxy.position, 0.0, "idle", "", P.M4_NAME, "", false, true)
	if not await until(func(): return server.net.players[id].get("held_item") == P.M4_NAME, "Switched equipment replicated"):
		return
	for i in P.M4_BURST_ROUNDS:
		net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	var expected := before - P.M4_BURST_ROUNDS * P.hull_hit_damage(P.M4_NAME, distance)
	await until(func(): return absf(host.health - expected) < .02 and local.health == host.health, "A complete burst from the external hand slot counts once per contact")
	proxy.remove_meta("aircraft_shot_due")
	before = host.health
	net.sync_player_state.rpc_id(1, id, proxy.position, 0.0, "idle", "", P.Shotgun.NAME, "", false, true)
	if not await until(func(): return server.net.players[id].get("held_item") == P.Shotgun.NAME, "New hand state received"):
		return
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	await create_timer(.15).timeout
	check(host.health == before and not proxy.has_meta("aircraft_shot_due"), "A visual hand label without a matching inventory item is insufficient")
	inv.append({"name":P.Shotgun.NAME, "type":"weapon_rifle", "quantity":1})
	net.sync_player_inventory.rpc_id(1, inv, 100.0, 100.0, 100.0, "", "", P.Shotgun.NAME, 1, false, false, 0.0, false, false, extra)
	net.player_shot_rifle.rpc_id(1, id, origin, Vector3.FORWARD)
	net.sync_player_inventory.rpc_id(1, [], 100.0, 100.0, 100.0, "", "", "", -1, false, false, 0.0)
	await until(func(): return host.health < before and local.health == host.health, "Switching equipment after launch preserves the flight")
	var loss := before - host.health
	check(loss > P.Shotgun.DAMAGE and loss <= P.Shotgun.PELLETS * P.Shotgun.DAMAGE, "Multiple contacts use only the shared per-contact budget")
	var actor := _avatar(server, false)
	before = host.health
	actor._apply_rifle_damage(host, host.hull_center(), 15.0, Vector3.BACK, false, true)
	check(absf(before - host.health - P.hull_hit_damage(P.Shotgun.NAME, 15.0)) < .001, "Local authoritative contact uses the same damage function")
	actor.queue_free()

	# A second real client takes off with the vehicle damaged earlier. Verify
	# that a final regular event also reaches the pilot and both seat replicas.
	var pilot := _world("SecondPlayer", false)
	if not await _connect_peer(pilot, server, peer.host.get_local_port()):
		return
	var aircraft := _spawn(pilot, Aircraft.CITY_ID)
	if not await until(func(): return aircraft.visible and aircraft.health == host.health, "Second player sees accumulated damage"):
		return
	aircraft.interact(pilot.player)
	aircraft.axes = Vector4(0,0,0,1)
	if not await until(func(): return host.occupant == pilot.net.get_my_id() and host.position.y > 3.0, "Other human takes off", 5500):
		return
	aircraft.axes = Vector4.ZERO
	if not await until(func(): return host.velocity.is_zero_approx(), "Server sees aircraft hover"):
		return
	host.apply_hull_damage(host.health - 1.0, 901)
	ammo.magazine = 1
	net.sync_player_state.rpc_id(1, id, proxy.position, 0.0, "idle", "", P.RIFLE_NAME, "", false, true)
	net.sync_player_inventory.rpc_id(1, inv, 100.0, 100.0, 100.0, "", "", P.RIFLE_NAME, 0, false, false, 0.0, false, false, extra)
	net.player_shot_rifle.rpc_id(1, id, origin, origin.direction_to(host.hull_center()))
	if not await until(func(): return host.destroyed and aircraft.destroyed and local.destroyed, "Human event destroys occupied aircraft on both clients"):
		return
	await until(func(): return host.landed and local.landed and aircraft.landed and not host.occupant \
		and pilot.player.rowing_boat == null and not local.occupant, "All peers agree on crash and exit")
	check(cay.health == cay.MAX_HEALTH and cay._subscribers.is_empty(), "The unsubscribed Cayo aircraft is unaffected")
	print("HELICOPTER_HIT_ERRORS=", errors)
