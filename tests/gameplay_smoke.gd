extends SceneTree

const CITY_SCRIPT = preload("res://scripts/city_wars.gd")


func _initialize() -> void:
	call_deferred("_run_gameplay_tests")


func _run_gameplay_tests() -> void:
	var game = CITY_SCRIPT.new()
	root.add_child(game)
	await process_frame

	assert(game.terrain_map.size() == 50, "City map must contain 50 rows.")
	assert(game.terrain_map[0].size() == 50, "City map must contain 50 columns.")
	assert(game._inside_map(Vector2i(0, 0)), "Top-left tile should be inside the map.")
	assert(game._inside_map(Vector2i(49, 49)), "Bottom-right tile should be inside the map.")
	assert(not game._inside_map(Vector2i(50, 50)), "Coordinates outside the city must be rejected.")

	var sample_cells := [Vector2i(0, 0), Vector2i(12, 17), Vector2i(25, 25), Vector2i(49, 49)]
	for cell in sample_cells:
		var screen_position: Vector2 = game._cell_to_screen(cell)
		var picked_cell: Vector2i = game._screen_to_cell(screen_position)
		assert(picked_cell == cell, "Isometric tile projection must round-trip at tile centres.")

	var build_cell := Vector2i(-1, -1)
	for y in range(50):
		for x in range(50):
			var candidate := Vector2i(x, y)
			if game._tile_kind(candidate) == "grass" and game._has_road_access(candidate) and game._business_at(candidate).is_empty() and game._rival_at(candidate).is_empty():
				build_cell = candidate
				break
		if build_cell.x >= 0:
			break
	assert(build_cell.x >= 0, "The city must contain a free roadside building plot.")

	game.wallet = 5000
	game.selected_cell = build_cell
	game.selected_build_type = "hot_dog"
	var initial_wallet: int = game.wallet
	game._attempt_build(build_cell)
	assert(game.businesses.size() == 1, "A valid build should create one business.")
	assert(game.wallet < initial_wallet, "Building a business must deduct War Bucks.")
	assert(game._income_per_minute() > 0, "An open business must generate income.")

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
	print("CITY WARS GAMEPLAY TESTS PASSED")
	quit(0)
