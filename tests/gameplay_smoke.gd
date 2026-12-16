extends SceneTree

const CITY_SCRIPT = preload("res://scripts/city_wars.gd")
var failures := 0


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("TEST FAILURE: " + message)


func _initialize() -> void:
	call_deferred("_run_gameplay_tests")


func _run_gameplay_tests() -> void:
	var game = CITY_SCRIPT.new()
	root.add_child(game)
	await process_frame

	_check(game.terrain_map.size() == 50, "City map must contain 50 rows.")
	assert(game.terrain_map[0].size() == 50, "City map must contain 50 columns.")
	assert(game.visual_textures.size() >= 8, "The isometric sprite assets should load.")
	assert(game.visual_textures.has("supermarket"), "The supermarket sprite should be available.")
	assert(game._district_for_cell(Vector2i(10, 10)) == "DOWNTOWN", "Downtown district boundaries should be stable.")
	assert(game._location_multiplier(Vector2i(10, 10)) >= 1.25, "Downtown locations should receive their footfall bonus.")
	game.camera_offset = Vector2(10000, 10000)
	game._clamp_camera()
	var max_pan := Vector2(maxf(0.0, 1600.0 * game.camera_zoom - game.get_viewport_rect().size.x * 0.5), maxf(0.0, 800.0 * game.camera_zoom - game.get_viewport_rect().size.y * 0.5))
	assert(absf(game.camera_offset.x) <= max_pan.x and absf(game.camera_offset.y) <= max_pan.y, "Camera movement should stay inside the city bounds.")
	assert(game._inside_map(Vector2i(0, 0)), "Top-left tile should be inside the map.")
	assert(game._inside_map(Vector2i(49, 49)), "Bottom-right tile should be inside the map.")
	assert(not game._inside_map(Vector2i(50, 50)), "Coordinates outside the city must be rejected.")

	var sample_cells := [Vector2i(0, 0), Vector2i(12, 17), Vector2i(25, 25), Vector2i(49, 49)]
	for cell in sample_cells:
		var screen_position: Vector2 = game._cell_to_screen(cell)
		var picked_cell: Vector2i = game._screen_to_cell(screen_position)
		assert(picked_cell == cell, "Isometric tile projection must round-trip at tile centres.")

	var build_cells: Array[Vector2i] = []
	for y in range(50):
		for x in range(50):
			var candidate := Vector2i(x, y)
			if game._tile_kind(candidate) == "grass" and game._has_road_access(candidate) and game._business_at(candidate).is_empty() and game._rival_at(candidate).is_empty():
				build_cells.append(candidate)
				if build_cells.size() >= 2:
					break
		if build_cells.size() >= 2:
			break
	assert(build_cells.size() >= 2, "The city must contain multiple free roadside building plots.")
	var build_cell: Vector2i = build_cells[0]

	game.wallet = 10000
	game.selected_cell = build_cell
	game.selected_build_type = "hot_dog"
	var initial_wallet: int = game.wallet
	game._attempt_build(build_cell)
	assert(game.businesses.size() == 1, "A valid build should create one business.")
	assert(game.wallet < initial_wallet, "Building a business must deduct War Bucks.")
	assert(game._income_per_minute() > 0, "An open business must generate income.")

	game.selected_cell = build_cells[1]
	game.selected_build_type = "supermarket"
	game._attempt_build(build_cells[1])
	assert(game.businesses.size() == 2, "A larger business type should also be constructible.")
	assert(game._income_per_minute() > 0, "The expanded business catalogue should generate income.")

	var created_business: Dictionary = game.businesses[0]
	var earnings_before_upgrade: int = game._business_income(created_business)
	game.selected_cell = build_cell
	game._upgrade_selected_business()
	assert(int(game.businesses[0].get("level", 1)) == 2, "Upgrade should raise the business level.")
	assert(game._business_income(game.businesses[0]) > earnings_before_upgrade, "An upgrade should improve earnings.")

	assert(not game.rival_businesses.is_empty(), "The local demo city should seed rival businesses.")
	var target: Dictionary = game.rival_businesses[0]
	var target_cell := Vector2i(int(target["x"]), int(target["y"]))
	var reputation_before: int = int(target.get("reputation", 75))
	game.last_attack_time = 0
	game.selected_cell = target_cell
	game._launch_attack("vandal")
	assert(game.heat > 0, "Sabotage must increase Heat.")
	assert(int(game.rival_businesses[0].get("reputation", 75)) < reputation_before, "Vandalism must reduce rival reputation.")

	game._save_game()
	var reloaded = CITY_SCRIPT.new()
	reloaded._load_game()
	assert(reloaded.businesses.size() == game.businesses.size(), "Businesses must survive save/reload.")
	assert(reloaded.wallet == game.wallet, "The War Bucks balance must survive save/reload.")
	assert(not reloaded.activity_events.is_empty(), "City news must survive save/reload.")

	game.queue_free()
	if failures == 0:
		print("CITY WARS GAMEPLAY TESTS PASSED")
		quit(0)
	else:
		push_error("CITY WARS GAMEPLAY TESTS FAILED: %d" % failures)
		quit(1)
