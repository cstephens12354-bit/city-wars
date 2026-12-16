extends Node2D

const GRID_SIZE := 50
const TILE_W := 64.0
const TILE_H := 32.0
const SAVE_PATH := "user://city_wars.save"
const LAND_COST := 50
const OFFLINE_CAP_MINUTES := 480

const BUSINESS_CATALOG := {
	"hot_dog": {"name": "Hot Dog Stand", "short": "H", "cost": 150, "income": 2, "colour": Color("#E6A23C")},
	"coffee": {"name": "Coffee Cart", "short": "C", "cost": 250, "income": 4, "colour": Color("#B77B54")},
	"shop": {"name": "Corner Shop", "short": "S", "cost": 400, "income": 6, "colour": Color("#6E9BC9")},
	"cafe": {"name": "Corner Cafe", "short": "CA", "cost": 700, "income": 9, "colour": Color("#A8754D")},
	"diner": {"name": "City Diner", "short": "D", "cost": 1000, "income": 13, "colour": Color("#D65E4E")},
	"supermarket": {"name": "Supermarket", "short": "SM", "cost": 2000, "income": 24, "colour": Color("#4A9B70")},
	"hotel": {"name": "City Hotel", "short": "HT", "cost": 3800, "income": 38, "colour": Color("#4D88B5")},
	"warehouse": {"name": "Warehouse", "short": "WH", "cost": 1800, "income": 20, "colour": Color("#82959B")}
}

var terrain_map: Array = []
var visual_textures: Dictionary = {}
var wallet: int = 500
var owned_tiles: Dictionary = {}
var rival_owned_tiles: Dictionary = {}
var businesses: Array[Dictionary] = []
var rival_businesses: Array[Dictionary] = []
var heat: int = 0
var last_attack_time: int = 0
var last_heat_event_time: int = 0
var ui_root: Control
var wars_panel: PanelContainer
var online_panel: PanelContainer
var online_status_label: Label
var network_inputs: Dictionary = {}
var online_mode := false
var remote_refresh_timer: Timer
var news_panel: PanelContainer
var leaderboard_panel: PanelContainer
var help_panel: PanelContainer
var leaderboard_list: VBoxContainer
var activity_events: Array[Dictionary] = []
var selected_cell := Vector2i(-1, -1)
var selected_build_type := ""
var camera_offset := Vector2(0, -12)
var camera_zoom := 0.82

var wallet_label: Label
var income_label: Label
var district_label: Label
var heat_label: Label
var status_label: Label
var selected_label: Label

var touch_points: Dictionary = {}
var touch_starts: Dictionary = {}
var mouse_press_position := Vector2.ZERO
var mouse_is_dragging := false

var income_timer: Timer
var save_timer: Timer
var last_income_tick: int = 0


func _ready() -> void:
	get_viewport().size_changed.connect(_on_viewport_resized)
	_generate_terrain()
	_load_visual_assets()
	_load_game()
	_seed_rivals()
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase != null:
		supabase.connect("request_succeeded", Callable(self, "_on_online_request_succeeded"))
		supabase.connect("request_failed", Callable(self, "_on_online_request_failed"))
	_create_interface()
	_create_timers()
	_refresh_interface()
	queue_redraw()


func _on_viewport_resized() -> void:
	_clamp_camera()
	queue_redraw()


func _generate_terrain() -> void:
	terrain_map.clear()
	for y in range(GRID_SIZE):
		var row: Array[String] = []
		for x in range(GRID_SIZE):
			row.append(_compute_tile_kind(Vector2i(x, y)))
		terrain_map.append(row)


func _load_visual_assets() -> void:
	var paths := {
		"hot_dog": "res://assets/sprites/hot_dog_stand.svg",
		"coffee": "res://assets/sprites/coffee_cart.svg",
		"shop": "res://assets/sprites/corner_shop.svg",
		"cafe": "res://assets/sprites/cafe.svg",
		"diner": "res://assets/sprites/diner.svg",
		"supermarket": "res://assets/sprites/supermarket.svg",
		"hotel": "res://assets/sprites/hotel.svg",
		"warehouse": "res://assets/sprites/warehouse.svg",
		"tree": "res://assets/sprites/tree.svg",
		"bridge": "res://assets/sprites/bridge.svg",
		"pond": "res://assets/sprites/pond.svg",
		"bench": "res://assets/sprites/bench.svg",
		"fountain": "res://assets/sprites/fountain.svg"
	}
	visual_textures.clear()
	for key in paths.keys():
		var texture = load(str(paths[key]))
		if texture is Texture2D:
			visual_textures[str(key)] = texture


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		if not online_mode:
			_settle_elapsed_income()
		_save_game()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		if online_mode:
			_request_remote_state()
		else:
			var earned := _settle_elapsed_income()
			if earned > 0:
				_set_status("Welcome back! Your businesses earned %d WB while you were away." % earned)
		_refresh_interface()
		queue_redraw()
		_save_game()


func _create_timers() -> void:
	income_timer = Timer.new()
	income_timer.wait_time = 60.0
	income_timer.timeout.connect(_on_income_tick)
	add_child(income_timer)
	income_timer.start()

	save_timer = Timer.new()
	save_timer.wait_time = 15.0
	save_timer.timeout.connect(_save_game)
	add_child(save_timer)
	save_timer.start()

	remote_refresh_timer = Timer.new()
	remote_refresh_timer.wait_time = 45.0
	remote_refresh_timer.timeout.connect(_request_remote_state)
	add_child(remote_refresh_timer)


func _create_interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui)
	ui_root = ui

	var top := ColorRect.new()
	top.color = Color("#172B32")
	top.anchor_right = 1.0
	top.offset_left = 14
	top.offset_top = 12
	top.offset_right = -14
	top.offset_bottom = 76
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(top)

	var compact_layout := get_viewport_rect().size.x < 900
	var header := HBoxContainer.new()
	header.anchor_right = 1.0
	header.anchor_bottom = 1.0
	header.offset_left = 12
	header.offset_top = 7
	header.offset_right = -12
	header.offset_bottom = -7
	header.add_theme_constant_override("separation", 6 if compact_layout else 18)
	top.add_child(header)

	var title := _make_label("CITY WARS", 19 if compact_layout else 25, Color("#FFFFFF"))
	title.custom_minimum_size.x = 118 if compact_layout else 190
	header.add_child(title)

	district_label = _make_label("DOWNTOWN  ·  DISTRICT 01", 12 if compact_layout else 15, Color("#BCD0D2"))
	district_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(district_label)

	wallet_label = _make_label("500 WB", 18 if compact_layout else 22, Color("#F4D36B"))
	wallet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_label.custom_minimum_size.x = 128 if compact_layout else 190
	header.add_child(wallet_label)

	income_label = _make_label("+0 WB / MIN", 12 if compact_layout else 16, Color("#A7D9AE"))
	income_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	income_label.custom_minimum_size.x = 112 if compact_layout else 155
	header.add_child(income_label)

	heat_label = _make_label("HEAT 0", 12 if compact_layout else 15, Color("#E98B70"))
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heat_label.custom_minimum_size.x = 68 if compact_layout else 90
	header.add_child(heat_label)

	var bottom := ColorRect.new()
	bottom.color = Color("#172B32")
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = 14
	bottom.offset_top = -105
	bottom.offset_right = -14
	bottom.offset_bottom = -12
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(bottom)

	var action_scroll := ScrollContainer.new()
	action_scroll.anchor_right = 1.0
	action_scroll.anchor_bottom = 1.0
	action_scroll.offset_left = 8
	action_scroll.offset_top = 8
	action_scroll.offset_right = -8
	action_scroll.offset_bottom = -8
	action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	action_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bottom.add_child(action_scroll)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 7)
	action_scroll.add_child(actions)

	_add_action_button(actions, "BUY PLOT\n50 WB", _buy_selected_plot)
	_add_action_button(actions, "HOT DOG\n150 WB", _select_build_mode.bind("hot_dog"))
	_add_action_button(actions, "COFFEE\n250 WB", _select_build_mode.bind("coffee"))
	_add_action_button(actions, "CORNER SHOP\n400 WB", _select_build_mode.bind("shop"))
	_add_action_button(actions, "CAFE\n700 WB", _select_build_mode.bind("cafe"))
	_add_action_button(actions, "DINER\n1,000 WB", _select_build_mode.bind("diner"))
	_add_action_button(actions, "SUPERMARKET\n2,000 WB", _select_build_mode.bind("supermarket"))
	_add_action_button(actions, "HOTEL\n3,800 WB", _select_build_mode.bind("hotel"))
	_add_action_button(actions, "WAREHOUSE\n1,800 WB", _select_build_mode.bind("warehouse"))
	_add_action_button(actions, "UPGRADE", _upgrade_selected_business)
	_add_action_button(actions, "SECURITY", _protect_selected_business)
	_add_action_button(actions, "INSURE", _insure_selected_business)
	_add_action_button(actions, "WARS", _show_wars_menu)
	_add_action_button(actions, "ONLINE", _show_online_menu)
	_add_action_button(actions, "NEWS", _show_news_menu)
	_add_action_button(actions, "RANK", _show_leaderboard)
	_add_action_button(actions, "HELP", _show_help_menu)
	_add_action_button(actions, "CANCEL", _cancel_build_mode)

	var zoom_controls := VBoxContainer.new()
	zoom_controls.anchor_left = 1.0
	zoom_controls.anchor_right = 1.0
	zoom_controls.anchor_top = 0.5
	zoom_controls.anchor_bottom = 0.5
	zoom_controls.offset_left = -76
	zoom_controls.offset_right = -16
	zoom_controls.offset_top = -70
	zoom_controls.offset_bottom = 70
	zoom_controls.add_theme_constant_override("separation", 8)
	ui.add_child(zoom_controls)
	_add_zoom_button(zoom_controls, "＋", _zoom_in)
	_add_zoom_button(zoom_controls, "−", _zoom_out)

	status_label = _make_label("Welcome to City Wars. Select a plot or choose a business to build.", 16, Color("#FFFFFF"))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.anchor_left = 0.04
	status_label.anchor_right = 0.96
	status_label.anchor_top = 1.0
	status_label.anchor_bottom = 1.0
	status_label.offset_left = 0
	status_label.offset_top = -151
	status_label.offset_right = 0
	status_label.offset_bottom = -112
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui.add_child(status_label)

	selected_label = _make_label("", 14, Color("#F7E7AD"))
	selected_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	selected_label.anchor_left = 0.08
	selected_label.anchor_right = 0.92
	selected_label.anchor_top = 0.0
	selected_label.anchor_bottom = 0.0
	selected_label.offset_left = 0
	selected_label.offset_top = 83
	selected_label.offset_right = 0
	selected_label.offset_bottom = 108
	ui.add_child(selected_label)


func _add_zoom_button(parent: VBoxContainer, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(58, 58)
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", Color("#FFFFFF"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#172B32")
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	button.add_theme_stylebox_override("normal", style)
	button.pressed.connect(action)
	parent.add_child(button)


func _zoom_in() -> void:
	_set_zoom(camera_zoom * 1.15)


func _zoom_out() -> void:
	_set_zoom(camera_zoom / 1.15)


func _make_label(value: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _add_action_button(parent: HBoxContainer, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(104, 62)
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 12)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#2C4B54")
	normal.corner_radius_top_left = 9
	normal.corner_radius_top_right = 9
	normal.corner_radius_bottom_left = 9
	normal.corner_radius_bottom_right = 9
	normal.content_margin_left = 6
	normal.content_margin_right = 6
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate()
	hover.bg_color = Color("#3C6873")
	button.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate()
	pressed.bg_color = Color("#D49A3A")
	button.add_theme_stylebox_override("pressed", pressed)

	button.pressed.connect(action)
	parent.add_child(button)


func _on_income_tick() -> void:
	if online_mode:
		return
	var earned := _settle_elapsed_income()
	_tick_rival_effects()
	_check_heat_consequences()
	heat = maxi(0, heat - 2)
	if earned > 0:
		_set_status("Your businesses earned %d War Bucks." % earned)
	_refresh_interface()
	queue_redraw()
	_save_game()


func _settle_elapsed_income() -> int:
	var now := int(Time.get_unix_time_from_system())
	if last_income_tick <= 0:
		last_income_tick = now
		return 0

	var elapsed_seconds := maxi(0, now - last_income_tick)
	if elapsed_seconds <= 0:
		return 0

	var credited_seconds := mini(elapsed_seconds, OFFLINE_CAP_MINUTES * 60)
	var credited_minutes := int(credited_seconds / 60)
	if elapsed_seconds > OFFLINE_CAP_MINUTES * 60:
		last_income_tick = now
	else:
		last_income_tick += credited_minutes * 60

	var earned := _income_per_minute() * credited_minutes
	wallet += earned
	return earned


func _income_per_minute() -> int:
	var total := 0
	for business in businesses:
		total += _business_income(business)
	return total


func _refresh_interface() -> void:
	if is_instance_valid(wallet_label):
		wallet_label.text = "%s WB" % _format_number(wallet)
	if is_instance_valid(district_label):
		if _inside_map(selected_cell):
			district_label.text = "%s DISTRICT" % _district_for_cell(selected_cell)
		else:
			district_label.text = "CITY OVERVIEW · 6 DISTRICTS"
	if is_instance_valid(income_label):
		income_label.text = "+%s WB / MIN" % _format_number(_income_per_minute())
	if is_instance_valid(heat_label):
		heat_label.text = "HEAT %d" % heat
		heat_label.add_theme_color_override("font_color", Color("#E98B70") if heat >= 50 else Color("#A7D9AE"))
	if is_instance_valid(selected_label):
		if _inside_map(selected_cell):
			var business := _business_at(selected_cell)
			var rival := _rival_at(selected_cell)
			if not business.is_empty():
				var level := int(business.get("level", 1))
				selected_label.text = "%s  ·  Level %d  ·  %s WB/min  ·  %s" % [str(BUSINESS_CATALOG[business["type"]]["name"]), level, str(_business_income(business)), _district_for_cell(selected_cell)]
			elif not rival.is_empty():
				selected_label.text = "%s · Rival business · Select WARS to attack" % str(rival.get("owner", "Rival"))
			elif _is_owned(selected_cell):
				selected_label.text = "Owned plot  ·  %s" % _cell_description(selected_cell)
			else:
				selected_label.text = _cell_description(selected_cell)
		else:
			selected_label.text = ""


func _format_number(value: int) -> String:
	return str(value)


func _set_status(message: String) -> void:
	if is_instance_valid(status_label):
		status_label.text = message


func _select_build_mode(kind: String) -> void:
	if not BUSINESS_CATALOG.has(kind):
		return
	selected_build_type = kind
	_set_status("Build mode: %s. Tap an empty grass plot. Land costs 50 WB if you don't own it." % BUSINESS_CATALOG[kind]["name"])


func _cancel_build_mode() -> void:
	selected_build_type = ""
	_set_status("Build mode cancelled. Tap a tile to inspect it.")


func _buy_selected_plot() -> void:
	if not _inside_map(selected_cell):
		_set_status("Tap an empty grass tile first.")
		return
	if _tile_kind(selected_cell) != "grass":
		_set_status("That tile is not available for development.")
		return
	if _is_owned(selected_cell):
		_set_status("You already own this plot.")
		return
	if not _business_at(selected_cell).is_empty() or not _rival_at(selected_cell).is_empty():
		_set_status("That plot is occupied by a business.")
		return
	if not _has_road_access(selected_cell):
		_set_status("Choose a plot beside a road.")
		return
	if online_mode:
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "buy_city_plot", {"p_x": selected_cell.x, "p_y": selected_cell.y})
		_set_status("Purchasing your plot in the shared city...")
		return
	if wallet < LAND_COST:
		_set_status("Not enough War Bucks. You need 50 WB.")
		return
	wallet -= LAND_COST
	owned_tiles[_cell_key(selected_cell)] = true
	_set_status("Plot purchased. Choose a business to build here.")
	_push_local_event("land", "You purchased a new plot of land.")
	_refresh_interface()
	queue_redraw()
	_save_game()


func _handle_map_tap(screen_position: Vector2) -> void:
	var cell := _screen_to_cell(screen_position)
	if not _inside_map(cell):
		return
	selected_cell = cell
	if selected_build_type != "":
		_attempt_build(cell)
	else:
		var business := _business_at(cell)
		var rival := _rival_at(cell)
		if not business.is_empty():
			var data: Dictionary = BUSINESS_CATALOG[business["type"]]
			var cover := "Insured" if bool(business.get("insured", false)) else "Uninsured"
			_set_status("%s · Level %d · %d WB/min · Security %d · %s." % [data["name"], int(business.get("level", 1)), _business_income(business), int(business.get("security", 0)), cover])
		elif not rival.is_empty():
			_set_status("Rival business owned by %s. Select WARS to choose a tactic." % str(rival.get("owner", "Rival")))
		elif _is_owned(cell):
			_set_status("You own this plot. Select a business to build.")
		elif rival_owned_tiles.has(_cell_key(cell)):
			_set_status("This plot belongs to %s. Choose another location." % str(rival_owned_tiles[_cell_key(cell)]))
		elif _tile_kind(cell) == "grass":
			_set_status("Available plot. Buy it for 50 WB, or choose a business to buy land and build.")
		else:
			_set_status("This tile is %s and cannot be developed." % _tile_kind(cell).replace("_", " "))
	_refresh_interface()
	queue_redraw()


func _attempt_build(cell: Vector2i) -> void:
	if _tile_kind(cell) != "grass":
		_set_status("Businesses can only be built on clear grass plots.")
		return
	if not _has_road_access(cell):
		_set_status("Businesses need road access. Choose a plot beside a road.")
		return
	if not _business_at(cell).is_empty() or not _rival_at(cell).is_empty():
		_set_status("There is already a business on this plot.")
		return

	var data: Dictionary = BUSINESS_CATALOG[selected_build_type]
	var land_cost := 0 if _is_owned(cell) else LAND_COST
	var total_cost := int(data["cost"]) + land_cost
	if online_mode:
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "build_city_business", {"p_x": cell.x, "p_y": cell.y, "p_type": selected_build_type})
		selected_build_type = ""
		_set_status("Building your business in the shared city...")
		return
	if wallet < total_cost:
		_set_status("You need %d WB for the business%s." % [total_cost, " and land" if land_cost > 0 else ""])
		return

	wallet -= total_cost
	owned_tiles[_cell_key(cell)] = true
	businesses.append({
		"x": cell.x,
		"y": cell.y,
		"type": selected_build_type,
		"level": 1,
		"security": 0,
		"insured": false,
		"built_at": int(Time.get_unix_time_from_system())
	})
	var name: String = str(data["name"])
	selected_build_type = ""
	_set_status("%s is open for business! It earns %d WB/min." % [name, data["income"]])
	_push_local_event("business", "You opened a %s." % name)
	_refresh_interface()
	queue_redraw()
	_save_game()


func _has_road_access(cell: Vector2i) -> bool:
	var neighbours := [
		cell + Vector2i(1, 0),
		cell + Vector2i(-1, 0),
		cell + Vector2i(0, 1),
		cell + Vector2i(0, -1)
	]
	for neighbour in neighbours:
		if _inside_map(neighbour) and _tile_kind(neighbour) in ["road", "bridge"]:
			return true
	return false


func _business_at(cell: Vector2i) -> Dictionary:
	for business in businesses:
		if int(business.get("x", -1)) == cell.x and int(business.get("y", -1)) == cell.y:
			return business
	return {}


func _is_owned(cell: Vector2i) -> bool:
	return bool(owned_tiles.get(_cell_key(cell), false))


func _cell_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _inside_map(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < GRID_SIZE and cell.y < GRID_SIZE


func _cell_description(cell: Vector2i) -> String:
	return "Tile %d, %d · %s" % [cell.x + 1, cell.y + 1, _tile_kind(cell).replace("_", " ").capitalize()]


func _is_water_base(cell: Vector2i) -> bool:
	if abs(cell.x - 10) <= 2 and abs(cell.y - 35) <= 2 and (abs(cell.x - 10) + abs(cell.y - 35) <= 4):
		return true
	var river_x := 39 + roundi(sin(float(cell.y) * 0.22) * 2.0)
	return cell.x == river_x and cell.y not in [8, 18, 28, 38]


func _tile_kind(cell: Vector2i) -> String:
	if not _inside_map(cell) or terrain_map.is_empty():
		return "void"
	return str(terrain_map[cell.y][cell.x])


func _compute_tile_kind(cell: Vector2i) -> String:
	if abs(cell.x - 10) <= 2 and abs(cell.y - 35) <= 2 and (abs(cell.x - 10) + abs(cell.y - 35) <= 4):
		return "water"

	var river_x := 39 + roundi(sin(float(cell.y) * 0.22) * 2.0)
	if cell.x == river_x:
		if cell.y in [8, 18, 28, 38]:
			return "bridge"
		return "water"

	if cell.x in [5, 15, 25, 35, 45] or cell.y in [8, 18, 28, 38]:
		return "road"

	if cell.x >= 27 and cell.x <= 34 and cell.y >= 30 and cell.y <= 36:
		if cell.x in [30, 31] or cell.y == 33:
			return "path"
		return "park"

	for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _is_water_base(cell + offset):
			return "shore"

	if (cell.x * 13 + cell.y * 17) % 31 == 0 or (cell.x * 7 + cell.y * 19) % 43 == 0:
		return "tree"
	return "grass"


func _cell_to_screen(cell: Vector2i) -> Vector2:
	var centre := Vector2(cell.x - 24.5, cell.y - 24.5)
	var iso := Vector2((centre.x - centre.y) * TILE_W * 0.5, (centre.x + centre.y) * TILE_H * 0.5)
	return get_viewport_rect().size * 0.5 + camera_offset + iso * camera_zoom


func _screen_to_cell(screen_position: Vector2) -> Vector2i:
	var relative := (screen_position - get_viewport_rect().size * 0.5 - camera_offset) / camera_zoom
	var dx := relative.x / (TILE_W * 0.5)
	var dy := relative.y / (TILE_H * 0.5)
	var centre_x := (dx + dy) * 0.5
	var centre_y := (dy - dx) * 0.5
	return Vector2i(roundi(centre_x + 24.5), roundi(centre_y + 24.5))


func _draw() -> void:
	for diagonal in range(GRID_SIZE * 2 - 1):
		for x in range(GRID_SIZE):
			var y := diagonal - x
			if y < 0 or y >= GRID_SIZE:
				continue
			var cell := Vector2i(x, y)
			var centre := _cell_to_screen(cell)
			var points := _tile_polygon(centre)
			var kind := _tile_kind(cell)
			draw_colored_polygon(points, _tile_colour(cell))
			if camera_zoom >= 0.48:
				draw_polyline(_closed_polygon(points), Color(0.10, 0.20, 0.20, 0.22), maxf(0.7, camera_zoom), true)
			match kind:
				"road":
					_draw_road_details(cell, centre)
				"water":
					_draw_water(centre)
				"park":
					_draw_park(centre, cell)
				"path":
					_draw_park_path(centre)
			if _is_owned(cell) and _business_at(cell).is_empty():
				draw_polyline(_closed_polygon(points), Color("#D7EFA4"), maxf(1.5, 2.0 * camera_zoom), true)
			elif rival_owned_tiles.has(_cell_key(cell)) and _business_at(cell).is_empty():
				draw_polyline(_closed_polygon(points), Color("#D77B68"), maxf(1.5, 2.0 * camera_zoom), true)

	for y in range(GRID_SIZE):
		for x in range(GRID_SIZE):
			var prop_cell := Vector2i(x, y)
			var prop_centre := _cell_to_screen(prop_cell)
			match _tile_kind(prop_cell):
				"tree":
					_draw_tree(prop_centre)
				"bridge":
					_draw_bridge(prop_centre)

	_draw_world_sprite("pond", Vector2i(10, 35), Vector2(150, 128))
	_draw_world_sprite("bench", Vector2i(28, 31), Vector2(88, 90))
	_draw_world_sprite("fountain", Vector2i(33, 35), Vector2(112, 116))

	for business in businesses:
		var cell := Vector2i(int(business["x"]), int(business["y"]))
		_draw_business(cell, str(business["type"]))
		if int(business.get("closed_until", 0)) > int(Time.get_unix_time_from_system()):
			var own_marker := _cell_to_screen(cell) + Vector2(0, -31 * camera_zoom)
			draw_circle(own_marker, maxf(3.0, 4.0 * camera_zoom), Color("#E9B95D"))
			draw_string(ThemeDB.fallback_font, own_marker + Vector2(7, -2), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(9, int(12 * camera_zoom)), Color("#FFFFFF"))

	for rival in rival_businesses:
		var rival_cell := Vector2i(int(rival["x"]), int(rival["y"]))
		_draw_business(rival_cell, str(rival["type"]))
		var marker := _cell_to_screen(rival_cell) + Vector2(0, -31 * camera_zoom)
		var marker_colour := Color("#E46B68")
		if int(rival.get("price_until", 0)) > int(Time.get_unix_time_from_system()) or int(rival.get("supply_until", 0)) > int(Time.get_unix_time_from_system()):
			marker_colour = Color("#E9B95D")
		draw_circle(marker, maxf(3.0, 4.0 * camera_zoom), marker_colour)
		if int(rival.get("closed_until", 0)) > int(Time.get_unix_time_from_system()):
			draw_string(ThemeDB.fallback_font, marker + Vector2(7, -2), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(9, int(12 * camera_zoom)), Color("#FFFFFF"))

	if _inside_map(selected_cell):
		draw_polyline(_closed_polygon(_tile_polygon(_cell_to_screen(selected_cell))), Color("#FFE078"), maxf(2.0, 3.0 * camera_zoom), true)


func _tile_polygon(centre: Vector2) -> PackedVector2Array:
	var half_w := TILE_W * 0.5 * camera_zoom
	var half_h := TILE_H * 0.5 * camera_zoom
	return PackedVector2Array([
		centre + Vector2(0, -half_h),
		centre + Vector2(half_w, 0),
		centre + Vector2(0, half_h),
		centre + Vector2(-half_w, 0)
	])


func _closed_polygon(points: PackedVector2Array) -> PackedVector2Array:
	var closed := points.duplicate()
	closed.append(points[0])
	return closed


func _tile_colour(cell: Vector2i) -> Color:
	match _tile_kind(cell):
		"road":
			return Color("#536168")
		"bridge":
			return Color("#8B7354")
		"water":
			return Color("#438DA8")
		"shore":
			return Color("#B8B083")
		"tree":
			return Color("#668A61")
		"park":
			return Color("#75A36B")
		"path":
			return Color("#C3B28B")
		_:
			var variation := (cell.x * 7 + cell.y * 11) % 5
			var shades := [Color("#83A96F"), Color("#89AE73"), Color("#7EA36B"), Color("#8BB276"), Color("#85A96E")]
			return shades[variation]


func _draw_world_sprite(key: String, cell: Vector2i, base_size: Vector2) -> void:
	if not visual_textures.has(key):
		return
	var texture: Texture2D = visual_textures[key]
	var size := base_size * camera_zoom
	var centre := _cell_to_screen(cell)
	var destination := Rect2(centre + Vector2(-size.x * 0.5, -size.y * 0.92), size)
	draw_texture_rect(texture, destination, false)


func _draw_tree(centre: Vector2) -> void:
	if visual_textures.has("tree"):
		var texture: Texture2D = visual_textures["tree"]
		var size := Vector2(104, 112) * camera_zoom
		draw_texture_rect(texture, Rect2(centre + Vector2(-size.x * 0.5, -size.y * 0.92), size), false)
		return
	var z := camera_zoom
	draw_colored_polygon(PackedVector2Array([centre + Vector2(-9, 0) * z, centre + Vector2(0, -5) * z, centre + Vector2(9, 0) * z, centre + Vector2(0, 5) * z]), Color("#647B50"))
	draw_rect(Rect2(centre + Vector2(-2, -4) * z, Vector2(4, 12) * z), Color("#76543A"))
	draw_circle(centre + Vector2(0, -13) * z, 10.0 * z, Color("#315E45"))
	draw_circle(centre + Vector2(-5, -16) * z, 6.5 * z, Color("#477A50"))
	draw_circle(centre + Vector2(5, -18) * z, 6.0 * z, Color("#5C8955"))
	draw_circle(centre + Vector2(-1, -20) * z, 4.0 * z, Color("#6D9B5B"))


func _draw_road_details(cell: Vector2i, centre: Vector2) -> void:
	var z := camera_zoom
	var axis_x := _tile_kind(cell + Vector2i(1, 0)) == "road" or _tile_kind(cell + Vector2i(-1, 0)) == "road"
	var axis_y := _tile_kind(cell + Vector2i(0, 1)) == "road" or _tile_kind(cell + Vector2i(0, -1)) == "road"
	if axis_x:
		draw_line(centre + Vector2(-9, -4.5) * z, centre + Vector2(9, 4.5) * z, Color("#D6CDA8"), maxf(1.0, 1.5 * z), true)
	if axis_y:
		draw_line(centre + Vector2(9, -4.5) * z, centre + Vector2(-9, 4.5) * z, Color("#D6CDA8"), maxf(1.0, 1.5 * z), true)
	if axis_x and axis_y:
		draw_circle(centre, maxf(1.0, 2.0 * z), Color("#E7D9A9"))


func _draw_bridge(centre: Vector2) -> void:
	if visual_textures.has("bridge"):
		var texture: Texture2D = visual_textures["bridge"]
		var size := Vector2(160, 120) * camera_zoom
		draw_texture_rect(texture, Rect2(centre + Vector2(-size.x * 0.5, -size.y * 0.90), size), false)
		return
	var z := camera_zoom
	draw_line(centre + Vector2(-19, -9) * z, centre + Vector2(19, 9) * z, Color("#D8C6A1"), maxf(2.0, 3.0 * z), true)
	draw_line(centre + Vector2(-17, -13) * z, centre + Vector2(17, 5) * z, Color("#725C46"), maxf(1.0, 1.5 * z), true)
	draw_line(centre + Vector2(-17, -5) * z, centre + Vector2(17, 13) * z, Color("#725C46"), maxf(1.0, 1.5 * z), true)


func _draw_water(centre: Vector2) -> void:
	var z := camera_zoom
	draw_line(centre + Vector2(-9, -3) * z, centre + Vector2(-1, -3) * z, Color("#A9DCE2"), maxf(1.0, 1.4 * z), true)
	draw_line(centre + Vector2(2, 4) * z, centre + Vector2(10, 4) * z, Color("#8DC7D5"), maxf(1.0, 1.3 * z), true)


func _draw_park(centre: Vector2, cell: Vector2i) -> void:
	var z := camera_zoom
	if (cell.x + cell.y) % 4 == 0:
		draw_circle(centre + Vector2(-7, -3) * z, maxf(1.0, 1.8 * z), Color("#F1D47B"))
	if (cell.x * 3 + cell.y) % 5 == 0:
		draw_circle(centre + Vector2(7, 2) * z, maxf(1.0, 1.5 * z), Color("#D5E5A0"))


func _draw_park_path(centre: Vector2) -> void:
	var z := camera_zoom
	draw_line(centre + Vector2(-9, 0) * z, centre + Vector2(9, 0) * z, Color("#D8C79F"), maxf(1.0, 2.0 * z), true)


func _draw_business(cell: Vector2i, kind: String) -> void:
	if not BUSINESS_CATALOG.has(kind):
		return
	var centre := _cell_to_screen(cell)
	var z := camera_zoom
	if visual_textures.has(kind):
		var texture: Texture2D = visual_textures[kind]
		var sprite_size := Vector2(144, 148) * z
		var own_business := _business_at(cell)
		if not own_business.is_empty():
			sprite_size.y += float(maxi(1, int(own_business.get("level", 1))) - 1) * 6.0 * z
		draw_texture_rect(texture, Rect2(centre + Vector2(-sprite_size.x * 0.5, -sprite_size.y * 0.92), sprite_size), false)
		return
	var data: Dictionary = BUSINESS_CATALOG[kind]
	var w := 19.0 * z
	var ground := PackedVector2Array([
		centre + Vector2(0, 3) * z,
		centre + Vector2(w, -5) * z,
		centre + Vector2(0, -13) * z,
		centre + Vector2(-w, -5) * z
	])
	draw_colored_polygon(ground, Color("#52605A"))

	var height := 30.0 * z
	var own_business := _business_at(cell)
	if not own_business.is_empty():
		height += float(maxi(1, int(own_business.get("level", 1))) - 1) * 7.0 * z
	var top := PackedVector2Array([
		ground[0] + Vector2(0, -height),
		ground[1] + Vector2(0, -height),
		ground[2] + Vector2(0, -height),
		ground[3] + Vector2(0, -height)
	])
	draw_colored_polygon(PackedVector2Array([ground[0], ground[1], top[1], top[0]]), Color("#B27C50"))
	draw_colored_polygon(PackedVector2Array([ground[0], ground[3], top[3], top[0]]), Color("#80523D"))
	draw_colored_polygon(top, data["colour"].lightened(0.10))
	draw_polyline(_closed_polygon(top), Color("#F6DDA4"), maxf(0.9, 1.1 * z), true)

	var front_window := PackedVector2Array([
		centre + Vector2(1, -9) * z,
		centre + Vector2(10, -13) * z,
		centre + Vector2(10, -5) * z,
		centre + Vector2(1, -1) * z
	])
	draw_colored_polygon(front_window, Color("#A7DCE1"))
	draw_polyline(_closed_polygon(front_window), Color("#EAF3DD"), maxf(0.7, z), true)
	var side_window := PackedVector2Array([
		centre + Vector2(-10, -13) * z,
		centre + Vector2(-2, -9) * z,
		centre + Vector2(-2, -1) * z,
		centre + Vector2(-10, -5) * z
	])
	draw_colored_polygon(side_window, Color("#8BC4CF"))
	draw_polyline(_closed_polygon(side_window), Color("#D6EAE5"), maxf(0.7, z), true)
	draw_colored_polygon(PackedVector2Array([
		centre + Vector2(-10, -22) * z,
		centre + Vector2(1, -27) * z,
		centre + Vector2(11, -22) * z,
		centre + Vector2(0, -17) * z
	]), data["colour"].darkened(0.25))
	draw_string(ThemeDB.fallback_font, centre + Vector2(-5 * z, -19 * z), str(data["short"]), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, int(12 * z)), Color("#FFFFFF"))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				mouse_press_position = event.position
				mouse_is_dragging = false
			else:
				if not mouse_is_dragging:
					_handle_map_tap(event.position)
				mouse_is_dragging = false
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(camera_zoom * 1.12)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(camera_zoom / 1.12)

	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if event.position.distance_to(mouse_press_position) > 5.0:
			mouse_is_dragging = true
			camera_offset += event.relative
			_clamp_camera()
			queue_redraw()

	elif event is InputEventScreenTouch:
		if event.pressed:
			touch_points[event.index] = event.position
			touch_starts[event.index] = event.position
		else:
			if touch_starts.has(event.index):
				var start: Vector2 = touch_starts[event.index]
				if start.distance_to(event.position) < 14.0 and touch_points.size() == 1:
					_handle_map_tap(event.position)
			touch_points.erase(event.index)
			touch_starts.erase(event.index)

	elif event is InputEventScreenDrag:
		if touch_points.has(event.index):
			var previous: Vector2 = touch_points[event.index]
			if touch_points.size() >= 2:
				var other_index = null
				for key in touch_points.keys():
					if key != event.index:
						other_index = key
						break
				if other_index != null:
					var other_position: Vector2 = touch_points[other_index]
					var old_distance := previous.distance_to(other_position)
					var new_distance: float = event.position.distance_to(other_position)
					if old_distance > 5.0:
						_set_zoom(camera_zoom * (new_distance / old_distance))
			else:
				camera_offset += event.relative
				_clamp_camera()
			touch_points[event.index] = event.position
			queue_redraw()


func _set_zoom(value: float) -> void:
	camera_zoom = clampf(value, 0.40, 1.45)
	_clamp_camera()
	queue_redraw()


func _clamp_camera() -> void:
	var half_view := get_viewport_rect().size * 0.5
	var half_map := Vector2(GRID_SIZE * TILE_W * 0.5, GRID_SIZE * TILE_H * 0.5) * camera_zoom
	var max_offset := Vector2(maxf(0.0, half_map.x - half_view.x), maxf(0.0, half_map.y - half_view.y))
	camera_offset.x = clampf(camera_offset.x, -max_offset.x, max_offset.x)
	camera_offset.y = clampf(camera_offset.y, -max_offset.y, max_offset.y)


func _save_game() -> void:
	var now := int(Time.get_unix_time_from_system())
	var data := {
		"wallet": wallet,
		"businesses": businesses,
		"rival_businesses": rival_businesses,
		"owned_tiles": owned_tiles.keys(),
		"heat": heat,
		"last_attack_time": last_attack_time,
		"last_heat_event_time": last_heat_event_time,
		"saved_at": now,
		"last_income_tick": last_income_tick,
		"activity_events": activity_events
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("City Wars could not save local game data.")
		return
	file.store_var(data)
	file.close()


func _load_game() -> void:
	var now := int(Time.get_unix_time_from_system())
	last_income_tick = now
	if not FileAccess.file_exists(SAVE_PATH):
		owned_tiles[_cell_key(Vector2i(24, 24))] = true
		return

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		owned_tiles[_cell_key(Vector2i(24, 24))] = true
		return
	var data = file.get_var()
	file.close()

	if not data is Dictionary:
		owned_tiles[_cell_key(Vector2i(24, 24))] = true
		return

	wallet = int(data.get("wallet", 500))
	businesses.clear()
	for item in data.get("businesses", []):
		if item is Dictionary:
			if not item.has("level"):
				item["level"] = 1
			if not item.has("security"):
				item["security"] = 0
			if not item.has("insured"):
				item["insured"] = false
			businesses.append(item)
	rival_businesses.clear()
	for rival_item in data.get("rival_businesses", []):
		if rival_item is Dictionary:
			rival_businesses.append(rival_item)
	heat = int(data.get("heat", 0))
	last_attack_time = int(data.get("last_attack_time", 0))
	last_heat_event_time = int(data.get("last_heat_event_time", 0))
	activity_events.clear()
	for event_item in data.get("activity_events", []):
		if event_item is Dictionary:
			activity_events.append(event_item)
	owned_tiles.clear()
	for key in data.get("owned_tiles", []):
		owned_tiles[str(key)] = true

	if owned_tiles.is_empty() and businesses.is_empty():
		owned_tiles[_cell_key(Vector2i(24, 24))] = true

	last_income_tick = int(data.get("last_income_tick", data.get("saved_at", now)))
	var offline_income := _settle_elapsed_income()
	if offline_income > 0:
		call_deferred("_set_status", "Welcome back! Your businesses earned %d WB while you were away." % offline_income)


func _business_income(business: Dictionary) -> int:
	var kind := str(business.get("type", ""))
	if not BUSINESS_CATALOG.has(kind):
		return 0
	if int(business.get("closed_until", 0)) > int(Time.get_unix_time_from_system()):
		return 0
	var base := int(BUSINESS_CATALOG[kind]["income"])
	var level := maxi(1, int(business.get("level", 1)))
	var cell := Vector2i(int(business.get("x", 24)), int(business.get("y", 24)))
	return int(ceil(float(base) * (1.0 + float(level - 1) * 0.25) * _location_multiplier(cell)))


func _location_multiplier(cell: Vector2i) -> float:
	var multiplier := 1.0
	if cell.x <= 15 and cell.y <= 18:
		multiplier = 1.25
	elif cell.x >= 36:
		multiplier = 1.20
	elif cell.x >= 25 and cell.y >= 20:
		multiplier = 1.12

	for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var neighbour: Vector2i = cell + offset
		if _inside_map(neighbour) and _tile_kind(neighbour) in ["park", "shore"]:
			multiplier += 0.05
			break
	return multiplier


func _district_for_cell(cell: Vector2i) -> String:
	if cell.x <= 15 and cell.y <= 18:
		return "DOWNTOWN"
	if cell.x >= 36:
		return "WATERFRONT"
	if cell.x >= 25 and cell.y >= 20:
		return "INDUSTRIAL"
	if cell.x >= 20 and cell.x <= 35 and cell.y < 20:
		return "SHOPPING QUARTER"
	return "RESIDENTIAL"


func _seed_rivals() -> void:
	if not rival_businesses.is_empty():
		return
	var seeds := [
		{"x": 7, "y": 9, "type": "shop", "owner": "Mason's Markets", "security": 0},
		{"x": 17, "y": 9, "type": "coffee", "owner": "Mason's Markets", "security": 1},
		{"x": 32, "y": 9, "type": "shop", "owner": "Harbour Group", "security": 0},
		{"x": 43, "y": 19, "type": "hot_dog", "owner": "Harbour Group", "security": 0},
		{"x": 17, "y": 29, "type": "coffee", "owner": "Fox & Co.", "security": 1},
		{"x": 33, "y": 39, "type": "shop", "owner": "Fox & Co.", "security": 0}
	]
	for seed in seeds:
		var cell := Vector2i(int(seed["x"]), int(seed["y"]))
		if _tile_kind(cell) == "grass" and _has_road_access(cell):
			seed["level"] = 1
			seed["reputation"] = 75
			seed["closed_until"] = 0
			seed["reputation_until"] = 0
			rival_businesses.append(seed)
	_save_game()


func _rival_at(cell: Vector2i) -> Dictionary:
	for rival in rival_businesses:
		if int(rival.get("x", -1)) == cell.x and int(rival.get("y", -1)) == cell.y:
			return rival
	return {}


func _upgrade_selected_business() -> void:
	if not _inside_map(selected_cell):
		_set_status("Select one of your businesses first.")
		return
	var business := _business_at(selected_cell)
	if business.is_empty():
		_set_status("Select one of your businesses to upgrade.")
		return
	var level := maxi(1, int(business.get("level", 1)))
	var kind := str(business.get("type", ""))
	if level >= 10:
		_set_status("This business has reached the maximum upgrade level.")
		return
	var cost := int(BUSINESS_CATALOG[kind]["income"]) * 75 * level
	if online_mode:
		if not business.has("id"):
			_set_status("This business is not linked to your online account.")
			return
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "upgrade_city_business", {"p_business_id": str(business["id"])})
		_set_status("Requesting a business upgrade...")
		return
	if wallet < cost:
		_set_status("You need %d WB for this upgrade." % cost)
		return
	wallet -= cost
	business["level"] = level + 1
	_set_status("%s upgraded to level %d. Earnings increased by 25%%." % [BUSINESS_CATALOG[kind]["name"], level + 1])
	_push_local_event("upgrade", "%s reached level %d." % [BUSINESS_CATALOG[kind]["name"], level + 1])
	_refresh_interface()
	queue_redraw()
	_save_game()


func _show_wars_menu() -> void:
	if is_instance_valid(wars_panel):
		wars_panel.queue_free()
		wars_panel = null
	wars_panel = PanelContainer.new()
	wars_panel.anchor_left = 0.5
	wars_panel.anchor_right = 0.5
	wars_panel.anchor_top = 0.5
	wars_panel.anchor_bottom = 0.5
	wars_panel.offset_left = -245
	wars_panel.offset_right = 245
	wars_panel.offset_top = -180
	wars_panel.offset_bottom = 180
	ui_root.add_child(wars_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	wars_panel.add_child(box)
	var heading := _make_label("CITY WARS  ·  HEAT %d/100" % heat, 22, Color("#E46B68"))
	box.add_child(heading)

	var target := _rival_at(selected_cell)
	if target.is_empty():
		var hint := _make_label("Tap a rival business on the map, then open WARS.", 16, Color("#FFFFFF"))
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(hint)
	else:
		var target_name := "%s · %s" % [str(target.get("owner", "Rival")), str(BUSINESS_CATALOG[target["type"]]["name"])]
		box.add_child(_make_label("Target: " + target_name, 17, Color("#F4D36B")))
		_add_menu_button(box, "FIRE BOMB  ·  250 WB", _launch_attack.bind("fire"))
		_add_menu_button(box, "VANDALISM  ·  150 WB", _launch_attack.bind("vandal"))
		_add_menu_button(box, "PRICE WAR  ·  200 WB", _launch_attack.bind("price"))
		_add_menu_button(box, "SUPPLY DISRUPTION  ·  180 WB", _launch_attack.bind("supply"))
	var close_button := Button.new()
	close_button.text = "CLOSE"
	close_button.custom_minimum_size.y = 42
	close_button.pressed.connect(_close_wars_menu)
	box.add_child(close_button)


func _add_menu_button(parent: VBoxContainer, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 44
	button.add_theme_font_size_override("font_size", 15)
	button.pressed.connect(action)
	parent.add_child(button)


func _close_wars_menu() -> void:
	if is_instance_valid(wars_panel):
		wars_panel.queue_free()
		wars_panel = null


func _launch_attack(attack_type: String) -> void:
	var target := _rival_at(selected_cell)
	if target.is_empty():
		_set_status("Select a rival business on the map first.")
		_close_wars_menu()
		return
	if online_mode:
		if not target.has("id"):
			_set_status("This rival is a local demo rival, not an online player.")
			return
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "attack_city_business", {"p_business_id": str(target["id"]), "p_attack_type": attack_type})
		_close_wars_menu()
		_set_status("Sending sabotage order to the shared city...")
		return
	var now := int(Time.get_unix_time_from_system())
	if now - last_attack_time < 60:
		_set_status("Attack cooldown: %d seconds." % (60 - (now - last_attack_time)))
		return

	var costs := {"fire": 250, "vandal": 150, "price": 200, "supply": 180}
	var heat_added := {"fire": 22, "vandal": 10, "price": 8, "supply": 12}
	var durations := {"fire": 300, "vandal": 600, "price": 900, "supply": 720}
	if not costs.has(attack_type):
		return
	var cost := int(costs[attack_type])
	if wallet < cost:
		_set_status("You need %d WB for this attack." % cost)
		return
	if heat >= 95:
		_set_status("Your Heat is too high. Lay low before attacking again.")
		return

	var rival_index := -1
	for i in range(rival_businesses.size()):
		if int(rival_businesses[i].get("x", -1)) == selected_cell.x and int(rival_businesses[i].get("y", -1)) == selected_cell.y:
			rival_index = i
			break
	if rival_index < 0:
		return

	wallet -= cost
	last_attack_time = now
	heat = mini(100, heat + int(heat_added[attack_type]))
	var duration := int(durations[attack_type])
	var protection := int(rival_businesses[rival_index].get("security", 0))
	duration = int(round(float(duration) * (1.0 - float(protection) * 0.18)))
	match attack_type:
		"fire":
			rival_businesses[rival_index]["closed_until"] = now + duration
			_set_status("Fire Bomb hit %s. Operations suspended temporarily." % rival_businesses[rival_index]["owner"])
			_push_local_event("attack", "You used a Fire Bomb against %s." % rival_businesses[rival_index]["owner"])
		"vandal":
			rival_businesses[rival_index]["reputation"] = maxi(20, int(rival_businesses[rival_index].get("reputation", 75)) - 15)
			rival_businesses[rival_index]["reputation_until"] = now + duration
			_set_status("Vandalism damaged the rival's reputation.")
			_push_local_event("attack", "You vandalised a rival business.")
		"price":
			rival_businesses[rival_index]["price_until"] = now + duration
			_set_status("Price war launched. Rival margins are reduced temporarily.")
			_push_local_event("attack", "You started a price war against a rival.")
		"supply":
			rival_businesses[rival_index]["supply_until"] = now + duration
			_set_status("Supply disruption launched against the rival.")
			_push_local_event("attack", "You disrupted a rival's supplies.")
	_close_wars_menu()
	_refresh_interface()
	queue_redraw()
	_save_game()


func _tick_rival_effects() -> void:
	var now := int(Time.get_unix_time_from_system())
	for i in range(rival_businesses.size()):
		if int(rival_businesses[i].get("closed_until", 0)) <= now:
			rival_businesses[i]["closed_until"] = 0
		if int(rival_businesses[i].get("reputation_until", 0)) > 0 and int(rival_businesses[i]["reputation_until"]) <= now:
			rival_businesses[i]["reputation"] = 75
			rival_businesses[i]["reputation_until"] = 0
		if int(rival_businesses[i].get("price_until", 0)) <= now:
			rival_businesses[i]["price_until"] = 0
		if int(rival_businesses[i].get("supply_until", 0)) <= now:
			rival_businesses[i]["supply_until"] = 0



func _protect_selected_business() -> void:
	if not _inside_map(selected_cell):
		_set_status("Select one of your businesses first.")
		return
	var business := _business_at(selected_cell)
	if business.is_empty():
		_set_status("Security can only be added to your own businesses.")
		return
	var level := int(business.get("security", 0))
	if level >= 2:
		_set_status("This business already has maximum security.")
		return
	var cost := 300 * (level + 1)
	if online_mode:
		if not business.has("id"):
			_set_status("This business is not linked to your online account.")
			return
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "set_city_security", {"p_business_id": str(business["id"])})
		_set_status("Upgrading online business security...")
		return
	if wallet < cost:
		_set_status("You need %d WB to upgrade security." % cost)
		return
	wallet -= cost
	business["security"] = level + 1
	_set_status("Security upgraded to level %d. This reduces disruption risk." % (level + 1))
	_push_local_event("defence", "You improved security at a business.")
	_refresh_interface()
	_save_game()


func _insure_selected_business() -> void:
	if not _inside_map(selected_cell):
		_set_status("Select one of your businesses first.")
		return
	var business := _business_at(selected_cell)
	if business.is_empty():
		_set_status("Insurance can only be added to your own businesses.")
		return
	if bool(business.get("insured", false)):
		_set_status("This business is already insured.")
		return
	if online_mode:
		if not business.has("id"):
			_set_status("This business is not linked to your online account.")
			return
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "insure_city_business", {"p_business_id": str(business["id"])})
		_set_status("Purchasing online business insurance...")
		return
	if wallet < 350:
		_set_status("You need 350 WB for business insurance.")
		return
	wallet -= 350
	business["insured"] = true
	_set_status("Business insured. The policy will cover one police disruption.")
	_push_local_event("defence", "You insured a business.")
	_refresh_interface()
	_save_game()


func _check_heat_consequences() -> void:
	if heat < 70 or businesses.is_empty():
		return
	var now := int(Time.get_unix_time_from_system())
	if now - last_heat_event_time < 600:
		return
	var target_index := randi_range(0, businesses.size() - 1)
	var target: Dictionary = businesses[target_index]
	var security := int(target.get("security", 0))
	var risk := maxi(5, heat - 50 - security * 22)
	last_heat_event_time = now
	if randi_range(1, 100) > risk:
		return

	if security >= 2:
		_set_status("Police investigation detected, but your security team prevented disruption.")
		_push_local_event("police", "Police investigated a business, but security prevented disruption.")
		_save_game()
		return

	var business_name := str(BUSINESS_CATALOG[target["type"]]["name"])
	if bool(target.get("insured", false)):
		target["insured"] = false
		target["closed_until"] = now + 60
		wallet -= mini(wallet, 40)
		_set_status("Police disrupted %s. Insurance covered most of the loss." % business_name)
		_push_local_event("police", "Police disrupted %s; insurance reduced the damage." % business_name)
	else:
		target["closed_until"] = now + 180
		var fine := mini(wallet, 120)
		wallet -= fine
		_set_status("Police raided %s. It is closed briefly and you paid a %d WB fine." % [business_name, fine])
		_push_local_event("police", "Police raided %s. You paid a %d WB fine." % [business_name, fine])
	_refresh_interface()
	queue_redraw()
	_save_game()



func _show_online_menu() -> void:
	if is_instance_valid(online_panel):
		online_panel.queue_free()
		online_panel = null
	online_panel = PanelContainer.new()
	online_panel.anchor_left = 0.5
	online_panel.anchor_right = 0.5
	online_panel.anchor_top = 0.5
	online_panel.anchor_bottom = 0.5
	var online_view := get_viewport_rect().size
	var online_width := minf(520.0, online_view.x - 24.0)
	var online_height := minf(500.0, online_view.y - 24.0)
	online_panel.offset_left = -online_width * 0.5
	online_panel.offset_right = online_width * 0.5
	online_panel.offset_top = -online_height * 0.5
	online_panel.offset_bottom = online_height * 0.5
	ui_root.add_child(online_panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 7)
	online_panel.add_child(outer)
	outer.add_child(_make_label("ONLINE CITY", 22, Color("#F4D36B")))
	var explanation := _make_label("Connect this install to the same shared city as other players.", 13, Color("#D8E4E6"))
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(explanation)

	var supabase: Variant = get_node_or_null("/root/Supabase")
	var saved_url := ""
	var saved_key := ""
	if supabase != null:
		saved_url = str(supabase.get("supabase_url"))
		saved_key = str(supabase.get("anon_key"))

	network_inputs.clear()
	_add_online_field(outer, "url", "Supabase project URL", saved_url)
	_add_online_field(outer, "key", "Supabase public anon key", saved_key)
	_add_online_field(outer, "username", "Username (for new accounts)", "")
	_add_online_field(outer, "email", "Email address", "")
	_add_online_field(outer, "password", "Password (8+ characters)", "", true)

	online_status_label = _make_label("Offline mode is ready. Configure Supabase to join a shared city.", 13, Color("#A7D9AE"))
	online_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(online_status_label)

	var first_row := HBoxContainer.new()
	first_row.add_theme_constant_override("separation", 6)
	outer.add_child(first_row)
	_add_online_button(first_row, "SAVE", _save_online_settings)
	_add_online_button(first_row, "CREATE ACCOUNT", _online_sign_up)
	_add_online_button(first_row, "SIGN IN", _online_sign_in)

	var second_row := HBoxContainer.new()
	second_row.add_theme_constant_override("separation", 6)
	outer.add_child(second_row)
	_add_online_button(second_row, "REFRESH CITY", _request_remote_state)
	_add_online_button(second_row, "SIGN OUT", _online_sign_out)
	_add_online_button(second_row, "CLOSE", _close_online_menu)


func _add_online_field(parent: VBoxContainer, key: String, placeholder: String, initial_value: String, secret: bool = false) -> void:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.text = initial_value
	field.custom_minimum_size.y = 38
	field.add_theme_font_size_override("font_size", 14)
	field.secret = secret
	parent.add_child(field)
	network_inputs[key] = field


func _add_online_button(parent: HBoxContainer, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(95, 42)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(action)
	parent.add_child(button)


func _online_field(key: String) -> String:
	if not network_inputs.has(key):
		return ""
	return str(network_inputs[key].text).strip_edges()


func _save_online_settings() -> void:
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase == null:
		_set_online_status("Network client is not loaded.")
		return
	if _online_field("url").is_empty() or _online_field("key").is_empty():
		_set_online_status("Enter the Supabase project URL and public anon key.")
		return
	supabase.call("configure", _online_field("url"), _online_field("key"))
	_set_online_status("Connection settings saved on this device.")


func _online_sign_up() -> void:
	_save_online_settings()
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase != null:
		supabase.call("sign_up", _online_field("email"), _online_field("password"), _online_field("username"))


func _online_sign_in() -> void:
	_save_online_settings()
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase != null:
		supabase.call("sign_in", _online_field("email"), _online_field("password"))


func _online_sign_out() -> void:
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase != null:
		supabase.call("sign_out")


func _close_online_menu() -> void:
	if is_instance_valid(online_panel):
		online_panel.queue_free()
		online_panel = null


func _set_online_status(message: String) -> void:
	if is_instance_valid(online_status_label):
		online_status_label.text = message
	_set_status(message)


func _request_remote_state() -> void:
	var supabase: Variant = get_node_or_null("/root/Supabase")
	if supabase == null or not bool(supabase.call("is_authenticated")):
		return
	supabase.call("call_rpc", "city_state", {})


func _on_online_request_succeeded(operation: String, data: Variant) -> void:
	match operation:
		"auth:login", "auth:refresh":
			online_mode = true
			if is_instance_valid(remote_refresh_timer):
				remote_refresh_timer.start()
			_request_remote_state()
			_set_online_status("Signed in. Loading the shared city...")
		"auth:signup":
			var supabase: Variant = get_node_or_null("/root/Supabase")
			if supabase != null and bool(supabase.call("is_authenticated")):
				online_mode = true
				if is_instance_valid(remote_refresh_timer):
					remote_refresh_timer.start()
				_request_remote_state()
				_set_online_status("Account created. Loading the shared city...")
			else:
				_set_online_status("Account created. Check your email if confirmation is enabled, then sign in.")
		"auth:logout":
			online_mode = false
			if is_instance_valid(remote_refresh_timer):
				remote_refresh_timer.stop()
			_set_online_status("Signed out. Local demo mode is active.")
		"rpc:city_state":
			_apply_remote_state(data)
			_set_online_status("Connected to the persistent shared city.")
		"rpc:city_leaderboard":
			_render_leaderboard(data)
		_:
			if operation.begins_with("rpc:"):
				_set_status("Online action completed. Refreshing city state...")
				_request_remote_state()


func _on_online_request_failed(operation: String, message: String) -> void:
	_set_online_status(message)
	if operation == "auth:login" or operation == "auth:refresh":
		online_mode = false
		if operation == "auth:refresh":
			var supabase: Variant = get_node_or_null("/root/Supabase")
			if supabase != null:
				supabase.call("sign_out")


func _timestamp_to_unix(value: Variant) -> int:
	if value == null:
		return 0
	if value is String:
		if str(value).is_empty():
			return 0
		return int(Time.get_unix_time_from_datetime_string(str(value)))
	if value is int or value is float:
		return int(value)
	return 0


func _apply_remote_state(data: Variant) -> void:
	if not data is Dictionary:
		_set_online_status("The shared city returned an invalid response.")
		return
	var player: Dictionary = data.get("player", {})
	wallet = int(player.get("war_bucks", wallet))
	heat = int(player.get("heat", heat))
	last_attack_time = _timestamp_to_unix(player.get("last_attack_at", null))

	owned_tiles.clear()
	for tile in data.get("my_tiles", []):
		if tile is Dictionary:
			owned_tiles[_cell_key(Vector2i(int(tile.get("x", -1)), int(tile.get("y", -1))))] = true
	rival_owned_tiles.clear()
	for tile in data.get("other_tiles", []):
		if tile is Dictionary:
			rival_owned_tiles[_cell_key(Vector2i(int(tile.get("x", -1)), int(tile.get("y", -1))))] = str(tile.get("owner", "Rival"))
	if owned_tiles.is_empty() and player.get("starter_x", null) != null and player.get("starter_y", null) != null:
		owned_tiles[_cell_key(Vector2i(int(player["starter_x"]), int(player["starter_y"])))] = true

	var remote_businesses: Array[Dictionary] = []
	for row in data.get("my_businesses", []):
		if row is Dictionary:
			var business: Dictionary = row.duplicate(true)
			business["type"] = str(business.get("business_type", business.get("type", "")))
			business["closed_until"] = _timestamp_to_unix(business.get("closed_until", null))
			remote_businesses.append(business)
			owned_tiles[_cell_key(Vector2i(int(business["x"]), int(business["y"])))] = true
	businesses = remote_businesses

	var remote_rivals: Array[Dictionary] = []
	for row in data.get("other_businesses", []):
		if row is Dictionary:
			var rival: Dictionary = row.duplicate(true)
			rival["closed_until"] = _timestamp_to_unix(rival.get("closed_until", null))
			var effect_until := _timestamp_to_unix(rival.get("effect_until", null))
			if rival.get("effect_type", "") == "price":
				rival["price_until"] = effect_until
			elif rival.get("effect_type", "") == "supply":
				rival["supply_until"] = effect_until
			elif rival.get("effect_type", "") == "vandal":
				rival["reputation_until"] = effect_until
			remote_rivals.append(rival)
	rival_businesses = remote_rivals
	activity_events.clear()
	for event_row in data.get("events", []):
		if event_row is Dictionary:
			activity_events.append(event_row.duplicate(true))
	_refresh_interface()
	if is_instance_valid(news_panel):
		_refresh_news_panel()
	queue_redraw()
	_save_game()


func _push_local_event(event_type: String, message: String) -> void:
	activity_events.push_front({
		"event_type": event_type,
		"message": message,
		"actor": "You",
		"created_at": int(Time.get_unix_time_from_system())
	})
	while activity_events.size() > 40:
		activity_events.pop_back()
	if is_instance_valid(news_panel):
		_refresh_news_panel()


func _show_news_menu() -> void:
	if is_instance_valid(news_panel):
		news_panel.queue_free()
		news_panel = null
	news_panel = PanelContainer.new()
	news_panel.anchor_left = 0.5
	news_panel.anchor_right = 0.5
	news_panel.anchor_top = 0.5
	news_panel.anchor_bottom = 0.5
	var news_view := get_viewport_rect().size
	var news_width := minf(460.0, news_view.x - 24.0)
	var news_height := minf(440.0, news_view.y - 24.0)
	news_panel.offset_left = -news_width * 0.5
	news_panel.offset_right = news_width * 0.5
	news_panel.offset_top = -news_height * 0.5
	news_panel.offset_bottom = news_height * 0.5
	ui_root.add_child(news_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	news_panel.add_child(outer)
	outer.add_child(_make_label("CITY NEWS", 22, Color("#F4D36B")))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size.y = 42
	close.pressed.connect(_close_news_menu)
	outer.add_child(close)
	_refresh_news_panel(list)


func _refresh_news_panel(target: VBoxContainer = null) -> void:
	if not is_instance_valid(news_panel):
		return
	if target == null:
		var scrolls := news_panel.find_children("*", "ScrollContainer", true, false)
		if scrolls.is_empty():
			return
		var lists := scrolls[0].find_children("*", "VBoxContainer", true, false)
		if lists.is_empty():
			return
		target = lists[0]
	for child in target.get_children():
		target.remove_child(child)
		child.queue_free()
	if activity_events.is_empty():
		var empty := _make_label("No city activity yet. Build a business or start a rivalry.", 14, Color("#D8E4E6"))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		target.add_child(empty)
		return
	for event in activity_events.slice(0, 25):
		var actor := str(event.get("actor", "City"))
		var message := str(event.get("message", ""))
		var row := PanelContainer.new()
		var line := VBoxContainer.new()
		line.add_child(_make_label(actor, 12, Color("#F4D36B")))
		var body := _make_label(message, 14, Color("#FFFFFF"))
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_child(body)
		row.add_child(line)
		target.add_child(row)


func _close_news_menu() -> void:
	if is_instance_valid(news_panel):
		news_panel.queue_free()
		news_panel = null



func _show_leaderboard() -> void:
	if is_instance_valid(leaderboard_panel):
		leaderboard_panel.queue_free()
		leaderboard_panel = null
	leaderboard_panel = PanelContainer.new()
	leaderboard_panel.anchor_left = 0.5
	leaderboard_panel.anchor_right = 0.5
	leaderboard_panel.anchor_top = 0.5
	leaderboard_panel.anchor_bottom = 0.5
	var leaderboard_view := get_viewport_rect().size
	var leaderboard_width := minf(470.0, leaderboard_view.x - 24.0)
	var leaderboard_height := minf(440.0, leaderboard_view.y - 24.0)
	leaderboard_panel.offset_left = -leaderboard_width * 0.5
	leaderboard_panel.offset_right = leaderboard_width * 0.5
	leaderboard_panel.offset_top = -leaderboard_height * 0.5
	leaderboard_panel.offset_bottom = leaderboard_height * 0.5
	ui_root.add_child(leaderboard_panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	leaderboard_panel.add_child(outer)
	outer.add_child(_make_label("CITY RANKINGS", 22, Color("#F4D36B")))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	leaderboard_list = VBoxContainer.new()
	leaderboard_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leaderboard_list.add_theme_constant_override("separation", 7)
	scroll.add_child(leaderboard_list)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size.y = 42
	close.pressed.connect(_close_leaderboard)
	outer.add_child(close)

	if online_mode:
		_add_leaderboard_line("Loading the shared city rankings...", Color("#D8E4E6"))
		var supabase: Variant = get_node_or_null("/root/Supabase")
		supabase.call("call_rpc", "city_leaderboard", {})
	else:
		_add_leaderboard_line("LOCAL DEMO · AI rivals are not real players", Color("#E9B95D"))
		_add_leaderboard_line("1. You · %s WB cash · %d businesses" % [_format_number(wallet), businesses.size()], Color("#FFFFFF"))
		_add_leaderboard_line("2. Mason's Markets · 2 demo businesses", Color("#D8E4E6"))
		_add_leaderboard_line("3. Harbour Group · 2 demo businesses", Color("#D8E4E6"))
		_add_leaderboard_line("4. Fox & Co. · 2 demo businesses", Color("#D8E4E6"))


func _add_leaderboard_line(value: String, colour: Color) -> void:
	if not is_instance_valid(leaderboard_list):
		return
	var label := _make_label(value, 14, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	leaderboard_list.add_child(label)


func _render_leaderboard(data: Variant) -> void:
	if not is_instance_valid(leaderboard_list):
		return
	for child in leaderboard_list.get_children():
		leaderboard_list.remove_child(child)
		child.queue_free()
	if not data is Array or data.is_empty():
		_add_leaderboard_line("No businesses have been ranked yet.", Color("#D8E4E6"))
		return
	var position := 1
	for row in data:
		if not row is Dictionary:
			continue
		var username := str(row.get("username", "Player"))
		var net_worth := int(row.get("net_worth", row.get("war_bucks", 0)))
		var count := int(row.get("business_count", 0))
		var line := "%d. %s · %s WB · %d businesses" % [position, username, _format_number(net_worth), count]
		_add_leaderboard_line(line, Color("#F4D36B") if position == 1 else Color("#FFFFFF"))
		position += 1


func _close_leaderboard() -> void:
	if is_instance_valid(leaderboard_panel):
		leaderboard_panel.queue_free()
		leaderboard_panel = null
		leaderboard_list = null



func _show_help_menu() -> void:
	if is_instance_valid(help_panel):
		help_panel.queue_free()
		help_panel = null
	help_panel = PanelContainer.new()
	help_panel.anchor_left = 0.5
	help_panel.anchor_right = 0.5
	help_panel.anchor_top = 0.5
	help_panel.anchor_bottom = 0.5
	var view := get_viewport_rect().size
	var panel_width := minf(520.0, view.x - 24.0)
	var panel_height := minf(500.0, view.y - 24.0)
	help_panel.offset_left = -panel_width * 0.5
	help_panel.offset_right = panel_width * 0.5
	help_panel.offset_top = -panel_height * 0.5
	help_panel.offset_bottom = panel_height * 0.5
	ui_root.add_child(help_panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	help_panel.add_child(outer)
	outer.add_child(_make_label("HOW TO PLAY CITY WARS", 22, Color("#F4D36B")))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 9)
	scroll.add_child(content)

	_add_help_section(content, "MOVE AROUND", "Drag one finger to move the city. Pinch to zoom. The + and − buttons are alternatives. Tap a tile to inspect it.")
	_add_help_section(content, "BUY AND BUILD", "Choose a clear grass plot beside a road. Buy Plot reserves the land for 50 WB. Or choose a business first to buy the plot and build in one action. The centre starter plot is already yours.")
	_add_help_section(content, "EARN AND EXPAND", "Businesses generate War Bucks every real game minute. Districts have different footfall: Downtown, Waterfront and Industrial plots can earn more. Nearby parks and the shoreline add a small bonus. Upgrade a selected business to increase its income; level 10 is the cap.")
	_add_help_section(content, "CITY WARS", "Tap a rival business, then open Wars. Fire Bombs close it briefly, Vandalism reduces reputation, and Price War or Supply Disruption reduces income temporarily. Attacks cost War Bucks and increase your Heat.")
	_add_help_section(content, "HEAT AND DEFENCE", "High Heat can trigger police fines and short closures. Upgrade business security and buy insurance to reduce the risk. Heat falls over time. Attacks cannot permanently destroy a business.")
	_add_help_section(content, "FAIR PLAY", "New online players are protected for 24 hours. A business cannot be attacked again for 10 minutes after an attack. Attackers also have a cooldown.")
	_add_help_section(content, "ONLINE CITY", "Open Online, enter your Supabase project URL and public anon/publishable key, then create an account or sign in. Without this setup the game runs a locally saved demo with AI rivals; local demo rankings are not real players.")
	_add_help_section(content, "SAVE AND OFFLINE", "Your local demo is saved automatically. Businesses continue earning while you are away, up to an eight-hour bank. Online earnings are calculated by the shared server.")
	var close := Button.new()
	close.text = "GOT IT"
	close.custom_minimum_size.y = 42
	close.pressed.connect(_close_help_menu)
	outer.add_child(close)


func _add_help_section(parent: VBoxContainer, heading: String, body_text: String) -> void:
	var heading_label := _make_label(heading, 14, Color("#F4D36B"))
	parent.add_child(heading_label)
	var body := _make_label(body_text, 13, Color("#FFFFFF"))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(body)


func _close_help_menu() -> void:
	if is_instance_valid(help_panel):
		help_panel.queue_free()
		help_panel = null

