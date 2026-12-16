class_name ContinentView
extends Node2D
## 2~40명 동적 대륙 2D 픽셀 렌더러 + LOD(Macro/Micro) + 실시간 픽셀 주민/기차/무역선/군사유닛/불꽃놀이 연출

signal nation_clicked(nation_id: int)

var map_sprite: Sprite2D
var _map_image: Image
var _map_texture: ImageTexture
var _unit_atlas: Texture2D = preload("res://assets/tiny_battle/tilemap_packed.png")
var _custom_atlas: Texture2D = preload("res://assets/custom_pixel_art.png")
var _map_font: Font = preload("res://assets/ui/web_default_font.tres")

var _tex_pier_wood: Texture2D = preload("res://assets/naval_assets/pier_wood.png")
var _tex_pier_concrete: Texture2D = preload("res://assets/naval_assets/pier_concrete.png")
var _tex_ship_cruiser: Texture2D = preload("res://assets/naval_assets/ship_cruiser_blue.png")
var _tex_ship_destroyer: Texture2D = preload("res://assets/naval_assets/ship_destroyer_dark.png")
var _tex_ship_frigate: Texture2D = preload("res://assets/naval_assets/ship_frigate_light.png")
var _tex_ship_carrier: Texture2D = preload("res://assets/naval_assets/ship_carrier.png")
var _tex_ship_patrol: Texture2D = preload("res://assets/naval_assets/ship_patrol.png")
var _tex_submarine: Texture2D = preload("res://assets/naval_assets/submarine.png")
var _tex_naval_hq: Texture2D = preload("res://assets/naval_assets/naval_hq.png")
var _tex_naval_radar: Texture2D = preload("res://assets/naval_assets/naval_radar.png")
var _tex_naval_turret: Texture2D = preload("res://assets/naval_assets/naval_turret.png")

var _tex_fighter_stealth: Texture2D = preload("res://assets/air_assets/fighter_stealth.png")
var _tex_fighter_camo: Texture2D = preload("res://assets/air_assets/fighter_camo.png")
var _tex_fighter_blue: Texture2D = preload("res://assets/air_assets/fighter_blue.png")
var _tex_transport_plane: Texture2D = preload("res://assets/air_assets/transport_plane.png")
var _tex_bomber_stealth: Texture2D = preload("res://assets/air_assets/bomber_stealth.png")
var _tex_heli_attack: Texture2D = preload("res://assets/air_assets/heli_attack.png")
var _tex_heli_chinook: Texture2D = preload("res://assets/air_assets/heli_chinook.png")
var _tex_hangar_heli: Texture2D = preload("res://assets/air_assets/hangar_heli.png")
var _tex_hangar_jet: Texture2D = preload("res://assets/air_assets/hangar_jet.png")
var _tex_control_tower: Texture2D = preload("res://assets/air_assets/control_tower.png")
var _tex_air_hq: Texture2D = preload("res://assets/air_assets/air_hq.png")
var _tex_radar_truck: Texture2D = preload("res://assets/air_assets/radar_truck.png")
var _tex_sam_truck: Texture2D = preload("res://assets/air_assets/sam_truck.png")
var _tex_aa_gun: Texture2D = preload("res://assets/air_assets/aa_gun.png")

var _tex_cit_walk: Array[Texture2D] = [
	preload("res://assets/characters/citizen_4.png"),
	preload("res://assets/characters/citizen_5.png"),
	preload("res://assets/characters/citizen_6.png"),
	preload("res://assets/characters/citizen_7.png")
]
var _tex_cit_idle: Array[Texture2D] = [
	preload("res://assets/characters/citizen_0.png"),
	preload("res://assets/characters/citizen_1.png"),
	preload("res://assets/characters/citizen_2.png"),
	preload("res://assets/characters/citizen_3.png")
]
var _tex_soldier_walk: Array[Texture2D] = [
	preload("res://assets/characters/soldier_4.png"),
	preload("res://assets/characters/soldier_5.png"),
	preload("res://assets/characters/soldier_6.png"),
	preload("res://assets/characters/soldier_7.png")
]
var _tex_wounded: Array[Texture2D] = [
	preload("res://assets/characters/wounded_0.png"),
	preload("res://assets/characters/wounded_1.png"),
	preload("res://assets/characters/wounded_2.png"),
	preload("res://assets/characters/wounded_6.png"),
	preload("res://assets/characters/wounded_7.png")
]
var _tex_fallen: Array[Texture2D] = [
	preload("res://assets/characters/fallen_0.png"),
	preload("res://assets/characters/fallen_1.png"),
	preload("res://assets/characters/fallen_3.png"),
	preload("res://assets/characters/fallen_4.png")
]

var is_micro_lod: bool = true
var selected_target_nation_id: int = 1
var _anim_time: float = 0.0
var _idle_redraw_accum: float = 0.0

## 실시간 걸어 다니는 픽셀 주민, 영토 건물, 해군/공군 기지, 미사일/유닛/이펙트 배열
var _citizens_by_nation: Dictionary = {}   ## nation_id -> Array[Dictionary]
var _buildings_by_nation: Dictionary = {}  ## nation_id -> Array[Dictionary]
var _naval_bases_by_nation: Dictionary = {} ## nation_id -> Dictionary
var _air_bases_by_nation: Dictionary = {}   ## nation_id -> Vector2
var _active_unit_transits: Array[Dictionary] = [] ## 기차/무역선/육군/해군/공군 폭격기 이동
var _missile_projectiles: Array[Dictionary] = []  ## 미사일/로켓/포탄 궤적
var _smoke_particles: Array[Dictionary] = []      ## 픽셀 연기 파티클
var _fireworks_effects: Array[Dictionary] = []    ## 문화 축제 & 평화 엔딩 픽셀 불꽃놀이
var _explosion_effects: Array[Dictionary] = []    ## 4프레임 픽셀 폭발 이펙트
var _char_bank: CharacterSpriteBank = null
var _city_bank: CitySpriteBank = null
var _city_slots_by_nation: Dictionary = {} ## nation_id -> Array[Dictionary] (경제 성장 시 1개씩 확장되는 도시 슬롯)
var _last_pixel_signature: String = ""


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_char_bank = CharacterSpriteBank.new()
	_char_bank.load_and_slice()
	_city_bank = CitySpriteBank.new()
	_city_bank.load_and_slice()


func rebuild_from_game_manager() -> void:
	if GameManager.map_data.is_empty():
		return
	_active_unit_transits.clear()
	_fireworks_effects.clear()
	_explosion_effects.clear()
	_last_pixel_signature = ""
	_map_image = Image.create(MapGenerator.GRID_WIDTH * 2, MapGenerator.GRID_HEIGHT * 2, false, Image.FORMAT_RGBA8)
	_map_texture = ImageTexture.create_from_image(_map_image)

	if not GameManager.nations.has(selected_target_nation_id):
		selected_target_nation_id = 1 if GameManager.nations.has(1) else 0

	_init_nation_cities()
	_init_nation_buildings()
	_init_naval_bases()
	_init_air_bases()
	refresh_territory_pixels()
	queue_redraw()


func set_lod_mode(micro: bool) -> void:
	is_micro_lod = micro
	queue_redraw()


## 국가 상태(평화 초록 / 전쟁 붉은빛 / 검게 탄 잿빛 폐허 / 멸망)에 맞춰 픽셀 지형 텍스처 갱신 (변경 시에만 재계산)
func refresh_territory_pixels() -> void:
	if _map_image == null or GameManager.map_data.is_empty():
		return

	var nations: Dictionary = GameManager.nations
	var sig_parts: PackedStringArray = [
		str(GameManager._territory_revision),
		str(GameManager.local_player_nation_id),
		str(selected_target_nation_id)
	]
	for nid: int in nations.keys():
		var nd: NationData = nations[nid]
		sig_parts.append("%d:%d:%d:%d" % [
			nid,
			int(nd.territory_state),
			1 if nd.is_devastated_ruin else 0,
			1 if nd.is_collapsed else 0
		])
	var new_sig := "|".join(sig_parts)
	if new_sig == _last_pixel_signature:
		queue_redraw()
		return
	_last_pixel_signature = new_sig

	var terrain_grid: Array = GameManager.map_data["terrain_grid"]
	var owner_grid: Array = GameManager.map_data["owner_grid"]

	for y in range(MapGenerator.GRID_HEIGHT):
		for x in range(MapGenerator.GRID_WIDTH):
			var px := x * 2
			var py := y * 2
			var t_type: int = terrain_grid[y][x]
			if t_type == MapGenerator.TerrainType.DEEP_OCEAN:
				var wave := ((x * 3 + y * 5) % 11 == 0)
				_fill_subcell(px, py, Color("#183E61"))
				if wave:
					_map_image.set_pixel(px, py, Color("#245987"))
				continue
			elif t_type == MapGenerator.TerrainType.COASTAL_WATER:
				_fill_subcell(px, py, Color("#2A6B99"))
				if ((x + y) % 5 == 0):
					_map_image.set_pixel(px + 1, py, Color("#3A82B5"))
				continue

			var oid: int = owner_grid[y][x]
			if oid < 0 or not nations.has(oid):
				_fill_subcell(px, py, Color("#4C8547"))
				continue

			var nation: NationData = nations[oid]
			var is_coast_edge := _is_coast_cell(x, y, terrain_grid)
			var base_col := _get_territory_pixel_color(nation, x, y)
			_fill_subcell(px, py, base_col)

			# 은은한 자연 지형 질감 (원색 노랑/분홍 모자이크 점을 제거하고 부드러운 명암만 부여)
			var h := ((x * 73856093) ^ (y * 19349663)) & 0xFF
			if nation.territory_state == NationData.TerritoryState.PEACE_PROSPERITY:
				if h < 22:
					_map_image.set_pixel(px + (h & 1), py + ((h >> 1) & 1), base_col.lightened(0.06))
				elif h < 48:
					_map_image.set_pixel(px, py, base_col.darkened(0.07))
			elif nation.territory_state == NationData.TerritoryState.ASHEN_RUIN:
				if h < 18:
					_map_image.set_pixel(px + (h & 1), py + ((h >> 1) & 1), Color("#1F1C1A"))
				elif h < 28:
					_map_image.set_pixel(px, py, Color("#5E3424"))

			# 해안 모래사장(1서브픽셀)
			if is_coast_edge:
				var beach := Color("#E0CB8F") if not nation.is_devastated_ruin else Color("#524D4A")
				if y > 0 and terrain_grid[y - 1][x] != MapGenerator.TerrainType.LAND:
					_map_image.set_pixel(px, py, beach)
					_map_image.set_pixel(px + 1, py, beach)
				if y + 1 < MapGenerator.GRID_HEIGHT and terrain_grid[y + 1][x] != MapGenerator.TerrainType.LAND:
					_map_image.set_pixel(px, py + 1, beach)
					_map_image.set_pixel(px + 1, py + 1, beach)
				if x > 0 and terrain_grid[y][x - 1] != MapGenerator.TerrainType.LAND:
					_map_image.set_pixel(px, py, beach)
					_map_image.set_pixel(px, py + 1, beach)
				if x + 1 < MapGenerator.GRID_WIDTH and terrain_grid[y][x + 1] != MapGenerator.TerrainType.LAND:
					_map_image.set_pixel(px + 1, py, beach)
					_map_image.set_pixel(px + 1, py + 1, beach)

			# 국경선 (셀 전체가 아니라 맞닿은 방향의 1서브픽셀 엣지만 표시하여 깔끔하게)
			var border_col := Color("#2B241D")
			if nation.nation_id == GameManager.local_player_nation_id:
				border_col = Color("#FFE055")
			elif nation.nation_id == selected_target_nation_id:
				border_col = Color("#FFFFFF")

			if x > 0 and owner_grid[y][x - 1] >= 0 and owner_grid[y][x - 1] != oid:
				_map_image.set_pixel(px, py, border_col)
				_map_image.set_pixel(px, py + 1, border_col)
			if x + 1 < MapGenerator.GRID_WIDTH and owner_grid[y][x + 1] >= 0 and owner_grid[y][x + 1] != oid:
				_map_image.set_pixel(px + 1, py, border_col)
				_map_image.set_pixel(px + 1, py + 1, border_col)
			if y > 0 and owner_grid[y - 1][x] >= 0 and owner_grid[y - 1][x] != oid:
				_map_image.set_pixel(px, py, border_col)
				_map_image.set_pixel(px + 1, py, border_col)
			if y + 1 < MapGenerator.GRID_HEIGHT and owner_grid[y + 1][x] >= 0 and owner_grid[y + 1][x] != oid:
				_map_image.set_pixel(px, py + 1, border_col)
				_map_image.set_pixel(px + 1, py + 1, border_col)

	_map_texture.update(_map_image)
	queue_redraw()


func _fill_subcell(px: int, py: int, col: Color) -> void:
	_map_image.set_pixel(px, py, col)
	_map_image.set_pixel(px + 1, py, col)
	_map_image.set_pixel(px, py + 1, col)
	_map_image.set_pixel(px + 1, py + 1, col)


func _get_territory_pixel_color(nation: NationData, x: int, y: int) -> Color:
	var hash_val := ((x * 73856093) ^ (y * 19349663)) & 0xFF
	match nation.territory_state:
		NationData.TerritoryState.PEACE_PROSPERITY:
			var hue_shift := float(nation.nation_id % 6) * 0.014
			var val_shift := float((nation.nation_id / 2) % 3) * 0.03
			var grass := Color.from_hsv(0.28 + hue_shift, 0.40, 0.64 + val_shift)
			if hash_val < 36:
				return grass.darkened(0.05)
			return grass

		NationData.TerritoryState.CONFLICT_ALERT:
			# 전쟁/시위 중인 붉은빛 긴장 영토
			if hash_val < 28:
				return Color("#9E332E")
			return Color("#7D3F32")

		NationData.TerritoryState.ASHEN_RUIN:
			# 검게 탄 잿빛 폐허 (초토화 - 생산량 0)
			if hash_val < 18:
				return Color("#221F1D") # 폭격 분화구
			elif hash_val < 30:
				return Color("#593122") # 잔불
			return Color("#3B3835")

		NationData.TerritoryState.COLLAPSED:
			# 멸망한 잿더미
			return Color("#242220") if (hash_val % 2 == 0) else Color("#2E2C2A")

	return Color("#58A85B")


func _is_border_cell(x: int, y: int, oid: int, owner_grid: Array) -> bool:
	if x > 0 and owner_grid[y][x - 1] >= 0 and owner_grid[y][x - 1] != oid:
		return true
	if x + 1 < MapGenerator.GRID_WIDTH and owner_grid[y][x + 1] >= 0 and owner_grid[y][x + 1] != oid:
		return true
	if y > 0 and owner_grid[y - 1][x] >= 0 and owner_grid[y - 1][x] != oid:
		return true
	if y + 1 < MapGenerator.GRID_HEIGHT and owner_grid[y + 1][x] >= 0 and owner_grid[y + 1][x] != oid:
		return true
	return false


func _is_coast_cell(x: int, y: int, terrain_grid: Array) -> bool:
	if x > 0 and terrain_grid[y][x - 1] != MapGenerator.TerrainType.LAND:
		return true
	if x + 1 < MapGenerator.GRID_WIDTH and terrain_grid[y][x + 1] != MapGenerator.TerrainType.LAND:
		return true
	if y > 0 and terrain_grid[y - 1][x] != MapGenerator.TerrainType.LAND:
		return true
	if y + 1 < MapGenerator.GRID_HEIGHT and terrain_grid[y + 1][x] != MapGenerator.TerrainType.LAND:
		return true
	return false


func _init_nation_cities() -> void:
	_city_slots_by_nation.clear()
	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		var slots: Array[Dictionary] = []
		# 0번 슬롯은 수도 인근 중심 도시
		slots.append({"pos": nation.capital_position + Vector2(-28, 12), "style_idx": nid % 6})

		# 나머지 1~7번 슬롯은 영토 내 서로 멀리 떨어진 셀에 Farthest-Point로 분산 배치
		var cells := nation.territory_cells
		if not cells.is_empty():
			for s in range(7):
				var best_pos := nation.capital_position
				var best_min_dist := -1.0
				var attempts := mini(36, cells.size())
				for _a in range(attempts):
					var c: Vector2i = cells[randi() % cells.size()]
					var wpos := (Vector2(c.x, c.y) + Vector2(0.5, 0.5)) * float(MapGenerator.CELL_PIXEL_SIZE)
					var min_d := INF
					for existing: Dictionary in slots:
						var d := wpos.distance_squared_to(existing["pos"] as Vector2)
						if d < min_d:
							min_d = d
					if min_d > best_min_dist:
						best_min_dist = min_d
						best_pos = wpos
				slots.append({"pos": best_pos, "style_idx": (nid + s + 1) % 12})
		_city_slots_by_nation[nid] = slots


func _init_pixel_citizens() -> void:
	_citizens_by_nation.clear()
	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		var slots: Array = _city_slots_by_nation.get(nid, [])
		var cells := nation.territory_cells
		var list: Array[Dictionary] = []
		for i in range(16):
			var start_pos := nation.capital_position
			var goal_pos := nation.capital_position
			if not cells.is_empty():
				var c_start: Vector2i = cells[randi() % cells.size()]
				var c_goal: Vector2i = cells[randi() % cells.size()]
				start_pos = (Vector2(c_start.x, c_start.y) + Vector2(0.5, 0.5)) * float(MapGenerator.CELL_PIXEL_SIZE)
				goal_pos = (Vector2(c_goal.x, c_goal.y) + Vector2(0.5, 0.5)) * float(MapGenerator.CELL_PIXEL_SIZE)
			elif not slots.is_empty():
				start_pos = (slots[i % slots.size()] as Dictionary)["pos"]
				goal_pos = (slots[(i + 1) % slots.size()] as Dictionary)["pos"]

			var dir := (goal_pos - start_pos).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2(1, 0)
			list.append({
				"pos": start_pos,
				"goal": goal_pos,
				"vel": dir * randf_range(16.0, 26.0),
				"shirt_color": Color.from_hsv(fmod(float(nid * 3 + i) * 0.13, 1.0), 0.65, 0.92)
			})
		_citizens_by_nation[nid] = list


func _init_nation_buildings() -> void:
	_buildings_by_nation.clear()
	var owner_grid: Array = GameManager.map_data.get("owner_grid", [])
	var terrain_grid: Array = GameManager.map_data.get("terrain_grid", [])
	if owner_grid.is_empty():
		return

	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		var b_list: Array[Dictionary] = []
		var offsets := [
			Vector2(-44, -22), Vector2(44, -20), Vector2(-48, 28),
			Vector2(46, 26), Vector2(-18, -42), Vector2(22, 42)
		]
		var kinds: Array[String] = []
		match nation.archetype:
			ThemeProfile.Archetype.AGRI_WELFARE:
				kinds = ["cottage", "windmill", "barn", "cottage", "windmill", "cottage"]
			ThemeProfile.Archetype.INDUSTRY_WAR:
				kinds = ["factory", "bunker", "cottage", "factory", "bunker", "cottage"]
			ThemeProfile.Archetype.TECH_TRADE:
				kinds = ["radar", "cottage", "harbor" if nation.is_coastal else "radar", "cottage", "school", "cottage"]
			ThemeProfile.Archetype.PROPAGANDA_REGIME:
				kinds = ["bunker", "hq_sub", "cottage", "bunker", "factory", "cottage"]

		for i in range(offsets.size()):
			var candidate: Vector2 = nation.capital_position + offsets[i]
			var gx := clampi(int(candidate.x / float(MapGenerator.CELL_PIXEL_SIZE)), 0, MapGenerator.GRID_WIDTH - 1)
			var gy := clampi(int(candidate.y / float(MapGenerator.CELL_PIXEL_SIZE)), 0, MapGenerator.GRID_HEIGHT - 1)
			if owner_grid[gy][gx] == nid and terrain_grid[gy][gx] == MapGenerator.TerrainType.LAND:
				b_list.append({
					"pos": Vector2(roundf(candidate.x), roundf(candidate.y)),
					"kind": kinds[i]
				})
		_buildings_by_nation[nid] = b_list


func _init_naval_bases() -> void:
	_naval_bases_by_nation.clear()
	var owner_grid: Array = GameManager.map_data.get("owner_grid", [])
	var terrain_grid: Array = GameManager.map_data.get("terrain_grid", [])
	if owner_grid.is_empty() or terrain_grid.is_empty():
		return

	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		if not nation.is_coastal:
			continue

		var best_shore := Vector2.ZERO
		var best_water := Vector2.ZERO
		var best_dist := 1e9
		for y in range(1, MapGenerator.GRID_HEIGHT - 1):
			for x in range(1, MapGenerator.GRID_WIDTH - 1):
				if owner_grid[y][x] != nid or terrain_grid[y][x] != MapGenerator.TerrainType.LAND:
					continue
				# 인접한 해안 물 타일 찾기
				var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
				for d: Vector2i in dirs:
					var nx := x + d.x
					var ny := y + d.y
					if terrain_grid[ny][nx] == MapGenerator.TerrainType.COASTAL_WATER:
						var shore_pos := Vector2(x, y) * float(MapGenerator.CELL_PIXEL_SIZE) + Vector2(8, 8)
						var dist := shore_pos.distance_squared_to(nation.capital_position)
						if dist < best_dist:
							best_dist = dist
							best_shore = shore_pos
							best_water = Vector2(nx, ny) * float(MapGenerator.CELL_PIXEL_SIZE) + Vector2(8, 8)
						break

		if best_dist < 1e8:
			_naval_bases_by_nation[nid] = {
				"shore": Vector2(roundf(best_shore.x), roundf(best_shore.y)),
				"water": Vector2(roundf(best_water.x), roundf(best_water.y))
			}


func _init_air_bases() -> void:
	_air_bases_by_nation.clear()
	var owner_grid: Array = GameManager.map_data.get("owner_grid", [])
	var terrain_grid: Array = GameManager.map_data.get("terrain_grid", [])
	if owner_grid.is_empty() or terrain_grid.is_empty():
		return

	var candidate_offsets := [
		Vector2(108, -16), Vector2(-108, -16), Vector2(96, 62),
		Vector2(-96, 62), Vector2(0, -84), Vector2(0, 78)
	]
	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		var chosen := nation.capital_position + Vector2(108, -16)
		for off: Vector2 in candidate_offsets:
			var pos := nation.capital_position + off
			var gx := clampi(int(pos.x / float(MapGenerator.CELL_PIXEL_SIZE)), 0, MapGenerator.GRID_WIDTH - 1)
			var gy := clampi(int(pos.y / float(MapGenerator.CELL_PIXEL_SIZE)), 0, MapGenerator.GRID_HEIGHT - 1)
			if owner_grid[gy][gx] == nid and terrain_grid[gy][gx] == MapGenerator.TerrainType.LAND:
				chosen = pos
				break
		_air_bases_by_nation[nid] = Vector2(roundf(chosen.x), roundf(chosen.y))


## 군사 공격/평화 액션 시 유닛 이동 및 미사일/폭발 이펙트 스폰
func spawn_military_transit(attacker_id: int, defender_id: int, unit_type: String) -> void:
	if not GameManager.nations.has(attacker_id) or not GameManager.nations.has(defender_id):
		return
	var a: NationData = GameManager.nations[attacker_id]
	var d: NationData = GameManager.nations[defender_id]

	var start_pos := a.capital_position
	if unit_type == "air_force" and _air_bases_by_nation.has(attacker_id):
		start_pos = _air_bases_by_nation[attacker_id]
	elif unit_type == "navy" and _naval_bases_by_nation.has(attacker_id):
		start_pos = _naval_bases_by_nation[attacker_id]["water"]

	var squadron_count := 1
	if unit_type == "air_force":
		squadron_count = clampi(a.air_force_power, 1, 4)
	elif unit_type == "navy":
		squadron_count = clampi(a.navy_power, 1, 3)
	elif unit_type == "army":
		squadron_count = clampi(a.army_power, 1, 3)

	for s in range(squadron_count):
		var form_offset := Vector2(float(s - squadron_count / 2) * 18.0, float(abs(s - squadron_count / 2)) * 12.0)
		_active_unit_transits.append({
			"kind": unit_type, # "army" | "navy" | "air_force"
			"variant": s,
			"from": start_pos + form_offset,
			"to": d.capital_position + form_offset * 0.5,
			"progress": -float(s) * 0.08,
			"speed": 0.90 if unit_type == "air_force" else 0.55
		})

	# 미사일/로켓/포탄 3발 연속 발사 (연기 궤적 + 착탄 시 4프레임 픽셀 폭발)
	var proj_kind := "missile" if unit_type == "air_force" else ("rocket" if unit_type == "navy" else "shell")
	for k in range(3):
		var spread := Vector2(randf_range(-28.0, 28.0), randf_range(-22.0, 22.0))
		_missile_projectiles.append({
			"kind": proj_kind,
			"from": start_pos + Vector2(randf_range(-10.0, 10.0), -10.0),
			"to": d.capital_position + spread,
			"progress": -float(k) * 0.18,
			"speed": 1.15 if proj_kind == "missile" else 0.95,
			"arc": 48.0 if proj_kind == "shell" else 32.0,
			"smoke_acc": 0.0
		})
	refresh_territory_pixels()


func spawn_peace_visual(payload: Dictionary) -> void:
	var ptype: String = payload.get("type", "")
	var actor_id: int = payload.get("actor_id", 0)
	var target_id: int = payload.get("target_id", payload.get("target_a_id", 0))
	if GameManager.nations.has(actor_id) and GameManager.nations.has(target_id):
		var a: NationData = GameManager.nations[actor_id]
		var b: NationData = GameManager.nations[target_id]
		var mid := (a.capital_position + b.capital_position) * 0.5
		if ptype == "cultural_festival" or ptype == "joint_project":
			spawn_fireworks_at(mid, 6)
		_active_unit_transits.append({
			"kind": "train" if a.neighbor_ids.has(target_id) else "trade_ship",
			"from": a.capital_position,
			"to": b.capital_position,
			"progress": 0.0,
			"speed": 0.45
		})
	refresh_territory_pixels()


func spawn_fireworks_at(world_pos: Vector2, count: int = 5) -> void:
	for i in range(count):
		_fireworks_effects.append({
			"pos": world_pos + Vector2(randf_range(-55.0, 55.0), randf_range(-45.0, 45.0)),
			"color": Color.from_hsv(randf(), 0.75, 1.0),
			"timer": 1.8 + randf() * 0.8,
			"max_timer": 2.4
		})


var _press_screen_pos: Vector2 = Vector2.ZERO

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_screen_pos = mb.position
			elif mb.position.distance_to(_press_screen_pos) <= 6.0:
				var local_pos := to_local(get_global_mouse_position())
				# 1. 완전 점령(합병)된 국가의 수도·배지 주변을 클릭한 경우 해당 피점령국을 우선 선택!
				var clicked_id := -1
				for nid: int in GameManager.nations.keys():
					var n: NationData = GameManager.nations[nid]
					if n.occupied_by_nation_id >= 0:
						if local_pos.distance_to(n.capital_position) <= 60.0 or local_pos.distance_to(n.capital_position + Vector2(0, -40)) <= 65.0:
							clicked_id = nid
							break

				# 2. 일반 영토 셀 클릭
				if clicked_id < 0:
					var gx := int(local_pos.x / float(MapGenerator.CELL_PIXEL_SIZE))
					var gy := int(local_pos.y / float(MapGenerator.CELL_PIXEL_SIZE))
					if gx >= 0 and gx < MapGenerator.GRID_WIDTH and gy >= 0 and gy < MapGenerator.GRID_HEIGHT:
						var owner_grid: Array = GameManager.map_data.get("owner_grid", [])
						if not owner_grid.is_empty():
							clicked_id = owner_grid[gy][gx]

				if clicked_id >= 0:
					selected_target_nation_id = clicked_id
					refresh_territory_pixels()
					nation_clicked.emit(clicked_id)


func _process(delta: float) -> void:
	if not visible or not GameManager.is_match_running or GameManager.is_teacher_paused:
		return

	var scaled_delta := delta * GameManager.speed_multiplier
	_anim_time += scaled_delta

	# 1. 기차 / 무역선 / 군사 유닛 이동
	for i in range(_active_unit_transits.size() - 1, -1, -1):
		var tr: Dictionary = _active_unit_transits[i]
		tr["progress"] = float(tr["progress"]) + float(tr["speed"]) * scaled_delta
		if float(tr["progress"]) >= 1.0:
			_active_unit_transits.remove_at(i)

	# 2-B. 미사일/로켓/포탄 포물선 이동 및 연기 궤적 생성
	for i in range(_missile_projectiles.size() - 1, -1, -1):
		var mp: Dictionary = _missile_projectiles[i]
		var prev_p := float(mp["progress"])
		var p := prev_p + float(mp["speed"]) * scaled_delta
		mp["progress"] = p
		if p >= 0.0 and p < 1.0:
			mp["smoke_acc"] = float(mp["smoke_acc"]) + scaled_delta
			if float(mp["smoke_acc"]) >= 0.045:
				mp["smoke_acc"] = 0.0
				var arc_y := -sin(p * PI) * float(mp["arc"])
				var mpos := (mp["from"] as Vector2).lerp(mp["to"] as Vector2, p) + Vector2(0.0, arc_y)
				_smoke_particles.append({
					"pos": mpos,
					"timer": 0.45,
					"max_timer": 0.45
				})
		if p >= 1.0:
			_explosion_effects.append({
				"pos": mp["to"],
				"timer": 1.2,
				"max_timer": 1.2
			})
			_missile_projectiles.remove_at(i)

	# 2-C. 연기 파티클 상승 및 소멸
	for i in range(_smoke_particles.size() - 1, -1, -1):
		var sp: Dictionary = _smoke_particles[i]
		sp["timer"] = float(sp["timer"]) - scaled_delta
		sp["pos"] = (sp["pos"] as Vector2) + Vector2(0.0, -10.0 * scaled_delta)
		if float(sp["timer"]) <= 0.0:
			_smoke_particles.remove_at(i)

	# 3. 불꽃놀이 및 폭발 타이머 갱신
	for i in range(_fireworks_effects.size() - 1, -1, -1):
		var fw: Dictionary = _fireworks_effects[i]
		fw["timer"] = float(fw["timer"]) - scaled_delta
		if float(fw["timer"]) <= 0.0:
			_fireworks_effects.remove_at(i)

	for i in range(_explosion_effects.size() - 1, -1, -1):
		var ex: Dictionary = _explosion_effects[i]
		ex["timer"] = float(ex["timer"]) - scaled_delta
		if float(ex["timer"]) <= 0.0:
			_explosion_effects.remove_at(i)

	var has_active_fx := (not _active_unit_transits.is_empty()) or (not _missile_projectiles.is_empty()) or (not _smoke_particles.is_empty()) or (not _fireworks_effects.is_empty()) or (not _explosion_effects.is_empty())
	if has_active_fx:
		_idle_redraw_accum = 0.0
		queue_redraw()
	else:
		_idle_redraw_accum += delta
		if _idle_redraw_accum >= 0.08:
			_idle_redraw_accum = 0.0
			queue_redraw()


func _draw() -> void:
	if GameManager.nations.is_empty():
		return

	if _map_texture != null:
		var world_rect := Rect2(
			Vector2.ZERO,
			Vector2(MapGenerator.GRID_WIDTH, MapGenerator.GRID_HEIGHT) * float(MapGenerator.CELL_PIXEL_SIZE)
		)
		draw_texture_rect(_map_texture, world_rect, false)

	var font := _map_font
	var border_midpoints: Dictionary = GameManager.map_data.get("border_midpoints", {})
	var view_rect := _get_visible_world_rect(180.0)

	# 1. 국경 공동 프로젝트(꽃길, 기차역, 평화의 다리, 국제 학교, 친환경 발전소) & 상시 기차/무역선 렌더링
	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		if nation.is_collapsed:
			continue
		for target_id: Variant in nation.joint_projects_by_neighbor.keys():
			var tid := int(target_id)
			if nid >= tid or not GameManager.nations.has(tid):
				continue
			var projects: Array = nation.joint_projects_by_neighbor[tid]
			if projects.is_empty():
				continue
			var other: NationData = GameManager.nations[tid]
			# 멸망/합병되었거나 서로 교전 중이면 교역 노선과 기차를 완전히 제거!
			if other.is_collapsed or nation.at_war_with.has(tid) or other.at_war_with.has(nid):
				continue
			var pair_key := "%d_%d" % [nid, tid]
			var mid: Vector2 = border_midpoints.get(pair_key, (nation.capital_position + other.capital_position) * 0.5)

			# 어느 한쪽이라도 전쟁 중이거나 초토화(폐허) 상태면 전시 교역 중단(기차 운행 정지 + 어두운 단절선)
			var route_suspended := nation.is_at_war() or other.is_at_war() or nation.is_devastated_ruin or other.is_devastated_ruin
			if route_suspended:
				draw_dashed_line(nation.capital_position, other.capital_position, Color(0.55, 0.45, 0.40, 0.45), 2.0, 6.0)
				if is_micro_lod:
					var mid_s := Vector2(roundf(mid.x), roundf(mid.y))
					draw_string(font, mid_s + Vector2(-34, -10), "[전시 운행중단]", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color("#FCA5A5"))
				continue

			# 꽃길 & 철도 선로 (평화 운행 중)
			draw_dashed_line(nation.capital_position, other.capital_position, Color("#F7E26B"), 3.0, 8.0)
			# 왕복 픽셀 기차 (기관차 + 객차) 애니메이션
			var t := pingpong(_anim_time * 0.35 + float(nid) * 0.2, 1.0)
			var train_pos := nation.capital_position.lerp(other.capital_position, t)
			var dir_x := other.capital_position.x - nation.capital_position.x
			var going_right := (dir_x >= 0.0) if fmod(_anim_time * 0.35 + float(nid) * 0.2, 2.0) < 1.0 else (dir_x < 0.0)
			var t_snap := Vector2(roundf(train_pos.x), roundf(train_pos.y))
			var loco_w := 20.0 if going_right else -20.0
			draw_texture_rect_region(_custom_atlas, Rect2(t_snap + Vector2(-loco_w * 0.5, -10), Vector2(loco_w, 20)), _tile_region(6, 0))
			var car_offset := Vector2(-18, 0) if going_right else Vector2(18, 0)
			draw_texture_rect_region(_custom_atlas, Rect2(t_snap + car_offset + Vector2(-loco_w * 0.5, -10), Vector2(loco_w, 20)), _tile_region(7, 0))

			# 국경 평화 건축물 픽셀 스프라이트 + 라벨
			var p_name := str(projects[0])
			var p_col := 4 # 평화의 다리/아치
			if p_name.contains("학교"):
				p_col = 5
			elif p_name.contains("발전소"):
				p_col = 6
			var mid_snap := Vector2(roundf(mid.x), roundf(mid.y))
			draw_texture_rect_region(_custom_atlas, Rect2(mid_snap - Vector2(14, 14), Vector2(28, 28)), _tile_region(p_col, 2))
			if is_micro_lod:
				var p_label := "%s (%d)" % [p_name, projects.size()]
				draw_string(font, mid_snap + Vector2(-36, -16), p_label, HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color("#FFF7D6"))

		# [국제 무역 협정] 해금 해안 국가의 해상 무역선 연출 (전시/폐허/봉쇄 시 운항 중단)
		if is_micro_lod and nation.is_coastal and nation.has_skill("eco_trade_1") and not nation.is_at_war() and not nation.is_devastated_ruin and nation.naval_blockade_timer <= 0.0:
			var ship_offset := Vector2(cos(_anim_time * 0.9 + float(nid)) * 38.0, sin(_anim_time * 0.9 + float(nid)) * 22.0)
			var ship_pos := Vector2(roundf(nation.capital_position.x + ship_offset.x), roundf(nation.capital_position.y + ship_offset.y))
			var flip_ship := -sin(_anim_time * 0.9 + float(nid)) < 0.0
			_draw_tex_proportional(_tex_ship_patrol, ship_pos, 0.25, flip_ship)

	# 1-B. 해안 국가 해군 기지 (해군력 증강에 따라 기지 확장, 원본 비율 유지)
	if is_micro_lod:
		for nid: int in _naval_bases_by_nation.keys():
			if not GameManager.nations.has(nid):
				continue
			var nation: NationData = GameManager.nations[nid]
			if nation.is_collapsed:
				continue
			var nb: Dictionary = _naval_bases_by_nation[nid]
			var shore: Vector2 = nb["shore"]
			var water: Vector2 = nb["water"]
			if not view_rect.has_point(shore):
				continue
			var tint := Color(0.55, 0.52, 0.50, 1.0) if nation.is_devastated_ruin else Color.WHITE

			# 부두 (해군력 1 이상 시 콘크리트 부두로 업그레이드)
			var pier_tex: Texture2D = _tex_pier_concrete if (nation.navy_power >= 1 or nation.archetype == ThemeProfile.Archetype.INDUSTRY_WAR) else _tex_pier_wood
			_draw_tex_proportional(pier_tex, water, 0.22, false, tint)
			_draw_tex_proportional(_tex_naval_hq, shore, 0.26, false, tint)

			if nation.navy_power >= 1:
				_draw_tex_proportional(_tex_naval_turret, shore + Vector2(22, -4), 0.25, false, tint)
			if nation.navy_power >= 2:
				_draw_tex_proportional(_tex_naval_radar, shore + Vector2(-22, -10), 0.22, false, tint)
			if nation.navy_power >= 3:
				_draw_tex_proportional(_tex_pier_wood, water + Vector2(-24, 6), 0.18, false, tint)

			# 정박 및 해안 순찰 함선 (물결 흔들림 + 물보라 픽셀 애니메이션)
			if not nation.is_devastated_ruin:
				var bob := roundf(sin(_anim_time * 2.2 + float(nid)) * 1.5)
				var ship_pos := water + Vector2(20, 6 + bob)
				_draw_tex_proportional(_tex_ship_patrol, ship_pos, 0.25)
				# 물결 픽셀 파동
				var wake_w := 14.0 + sin(_anim_time * 4.0 + float(nid)) * 4.0
				draw_rect(Rect2(ship_pos + Vector2(-wake_w * 0.5, 6), Vector2(wake_w, 2)), Color(0.85, 0.96, 1.0, 0.7), true)
				if nation.navy_power >= 1:
					# 해안 순찰정 왕복 이동
					var patrol_x := sin(_anim_time * 0.8 + float(nid)) * 22.0
					var p_pos := water + Vector2(roundf(patrol_x), -16 + bob)
					_draw_tex_proportional(_tex_ship_patrol, p_pos, 0.20, cos(_anim_time * 0.8 + float(nid)) < 0.0)
				if nation.navy_power >= 2:
					_draw_tex_proportional(_tex_submarine, water + Vector2(-20, 14 - bob), 0.28)
					_draw_tex_proportional(_tex_ship_frigate, water + Vector2(26, -12 + bob), 0.22)
				if nation.navy_power >= 3:
					_draw_tex_proportional(_tex_ship_cruiser, water + Vector2(4, 22 + bob), 0.24)
				if nation.navy_power >= 5:
					_draw_tex_proportional(_tex_ship_carrier, water + Vector2(-24, -14 - bob), 0.24)

	# 1-C. 공군 기지 (공군력 증강에 따라 활주로/격납고/방공망 확장 + 실시간 레이더·초계기 애니메이션)
	if is_micro_lod:
		for nid: int in _air_bases_by_nation.keys():
			if not GameManager.nations.has(nid):
				continue
			var nation: NationData = GameManager.nations[nid]
			if nation.is_collapsed:
				continue
			var base_pos: Vector2 = _air_bases_by_nation[nid]
			if not view_rect.has_point(base_pos):
				continue
			var tint := Color(0.55, 0.52, 0.50, 1.0) if nation.is_devastated_ruin else Color.WHITE

			# 공군력 0: 깔끔한 활주로 패드 + 관제탑
			draw_rect(Rect2(base_pos + Vector2(-34, -10), Vector2(68, 22)), Color("#3B4046"), true)
			draw_rect(Rect2(base_pos + Vector2(-34, -10), Vector2(68, 22)), Color("#1D2024"), false, 1.5)
			draw_dashed_line(base_pos + Vector2(-28, 1), base_pos + Vector2(28, 1), Color("#E5E8EB"), 1.5, 5.0)

			var tower_pos := base_pos + Vector2(-22, -12)
			_draw_tex_proportional(_tex_control_tower, tower_pos, 0.24, false, tint)
			if not nation.is_devastated_ruin:
				var beacon_on := int(floorf(_anim_time * 3.0 + float(nid))) % 2 == 0
				draw_rect(Rect2(tower_pos + Vector2(-1, -15), Vector2(3, 3)), Color("#FF3B30") if beacon_on else Color("#66FF88"), true)

			if nation.air_force_power >= 1:
				_draw_tex_proportional(_tex_hangar_jet, base_pos + Vector2(12, -10), 0.26, false, tint)
				if not nation.is_devastated_ruin:
					# 기지 상공을 여유 있게 선회하는 초계 전투기 1대만 깔끔히 표시
					var orbit_ang := _anim_time * 1.1 + float(nid)
					var jet_pos := base_pos + Vector2(cos(orbit_ang) * 38.0, sin(orbit_ang) * 24.0)
					var jet_dir := Vector2(-sin(orbit_ang) * 38.0, cos(orbit_ang) * 24.0).angle() + PI * 0.5
					var j_tex := _tex_fighter_stealth if nation.air_force_power >= 5 else _tex_fighter_camo
					var j_sz := j_tex.get_size() * 0.24
					draw_set_transform(jet_pos, jet_dir, Vector2.ONE)
					draw_texture_rect(j_tex, Rect2(-j_sz * 0.5, j_sz), false)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if nation.air_force_power >= 3:
				_draw_tex_proportional(_tex_air_hq, base_pos + Vector2(34, -8), 0.22, false, tint)

	# 2. 각 국가 영토 건물, 수도, 픽셀 주민/군인(Micro LOD), 국가명 및 상태 배지 렌더링
	for nid: int in GameManager.nations.keys():
		var nation: NationData = GameManager.nations[nid]
		var cap := nation.capital_position
		if not view_rect.has_point(cap):
			continue
		var is_local := (nid == GameManager.local_player_nation_id)
		var is_selected := (nid == selected_target_nation_id)

		# 확대 시(Micro LOD): 통일된 고품질 도시 건물 에셋(수도 시청 + 확장 도시) 및 상세 수치 표시
		if is_micro_lod and not nation.is_collapsed:
			if _city_bank != null and not _city_bank.residential_buildings.is_empty():
				var city_slots: Array = _city_slots_by_nation.get(nid, [])
				var target_city_cnt := mini(nation.get_target_city_count(), city_slots.size())
				for ci in range(target_city_cnt):
					var slot: Dictionary = city_slots[ci]
					var c_pos: Vector2 = cap if ci == 0 else (slot["pos"] as Vector2)
					var city_tex := _pick_city_texture(nation, ci, int(slot["style_idx"]))
					if city_tex != null:
						var t_sz := city_tex.get_size()
						var desired_h := 44.0 if ci == 0 else 30.0
						var sc := desired_h / maxf(1.0, t_sz.y)
						var draw_sz := Vector2(roundf(t_sz.x * sc), roundf(t_sz.y * sc))
						var d_rect := Rect2(c_pos - Vector2(draw_sz.x * 0.5, draw_sz.y * 0.72), draw_sz)
						draw_rect(Rect2(d_rect.position + Vector2(3, draw_sz.y * 0.72), Vector2(draw_sz.x - 2, draw_sz.y * 0.28)), Color(0, 0, 0, 0.26), true)
						draw_texture_rect(city_tex, d_rect, false)

			# 자원·군사력·점령 상세 태그 (수도 건물 아래쪽 여백에 깔끔한 다크 카드)
			var total_mil := nation.army_power + nation.navy_power + nation.air_force_power
			var lost_b := nation.get_lost_city_blocks_count()
			var occ_suffix := (" | 🏴피점령 %d/9" % lost_b) if lost_b > 0 else ""
			var detail_str := "인구 %d | 금 %d | 행복 %d%% | 군 %d%s" % [
				nation.population,
				nation.gold,
				int(round(nation.get_displayed_happiness())),
				total_mil,
				occ_suffix
			]
			var card_w := 240.0 if lost_b == 0 else 300.0
			var card_rect := Rect2(cap + Vector2(-card_w * 0.5, 22), Vector2(card_w, 22))
			draw_rect(card_rect, Color(0.08, 0.10, 0.14, 0.88), true)
			draw_rect(card_rect, Color(0.35, 0.42, 0.52, 0.75), false, 1.5)
			draw_string(font, cap + Vector2(-card_w * 0.5 + 10, 38), detail_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#F2F5F8"))

		# 축소/확대 공통: 국가명 & 상태 배지 (수도 건물 위쪽에 모던 픽셀 배지)
		var state_color := Color("#6EE7B7")
		var state_tag := "평화"
		match nation.territory_state:
			NationData.TerritoryState.CONFLICT_ALERT:
				state_color = Color("#FCA5A5")
				state_tag = "교전/위기"
			NationData.TerritoryState.ASHEN_RUIN:
				state_color = Color("#D1D5DB")
				state_tag = "초토화"
			NationData.TerritoryState.COLLAPSED:
				state_color = Color("#9CA3AF")
				state_tag = "합병/멸망"

		if nation.occupied_by_nation_id >= 0 and GameManager.nations.has(nation.occupied_by_nation_id):
			var ruler: NationData = GameManager.nations[nation.occupied_by_nation_id]
			state_tag = "%s령" % ruler.nation_name

		var title_prefix := "★ " if is_local else ("▶ " if is_selected else "")
		var banner_text := "%s%s [%s]" % [title_prefix, nation.nation_name, state_tag]
		var box_w := 174.0
		var box_rect := Rect2(cap + Vector2(-box_w * 0.5, -52), Vector2(box_w, 24))
		draw_rect(box_rect, Color(0.09, 0.11, 0.16, 0.92), true)
		draw_rect(box_rect, Color("#FBBF24") if is_local else (Color("#38BDF8") if is_selected else state_color), false, 2.0)
		draw_string(font, cap + Vector2(-box_w * 0.5 + 10, -35), banner_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#FFFFFF") if is_local else state_color)

	# 3. 실시간 군사 출격(전투기 편대/전함/탱크) 및 외교 사절 이동 렌더링
	for tr: Dictionary in _active_unit_transits:
		var p := float(tr["progress"])
		if p < 0.0 or p > 1.0:
			continue
		var from_p: Vector2 = tr["from"]
		var to_p: Vector2 = tr["to"]
		var pos := from_p.lerp(to_p, p)
		var flip_x := to_p.x < from_p.x
		var dir_w := 24.0 if not flip_x else -24.0
		var kind: String = tr["kind"]
		var variant := int(tr.get("variant", 0))
		if kind == "air_force":
			# 공군 공격: 전투기/스텔스기 편대가 비행 방향으로 회전하여 출격
			var jet_tex: Texture2D = _tex_fighter_camo
			if variant == 1:
				jet_tex = _tex_fighter_blue
			elif variant >= 2:
				jet_tex = _tex_fighter_stealth
			var angle := (to_p - from_p).angle() + PI * 0.5
			var sz := jet_tex.get_size() * 0.34
			draw_set_transform(pos, angle, Vector2.ONE)
			draw_texture_rect(jet_tex, Rect2(-sz * 0.5, sz), false)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif kind == "army":
			if _char_bank != null and not _char_bank.soldiers.is_empty():
				var march_f := 1 + (int(floorf(_anim_time * 8.0)) % mini(4, maxi(1, _char_bank.soldiers.size() - 1)))
				var sol_tex: AtlasTexture = _char_bank.soldiers[mini(march_f, _char_bank.soldiers.size() - 1)]
				var s_sz := sol_tex.get_size() * 0.55
				var s_w := s_sz.x if not flip_x else -s_sz.x
				draw_texture_rect(sol_tex, Rect2(pos - Vector2(s_w * 0.5, s_sz.y * 0.8), Vector2(s_w, s_sz.y)), false)
			else:
				draw_texture_rect_region(_unit_atlas, Rect2(pos - Vector2(dir_w * 0.5, 12), Vector2(dir_w, 24)), _tile_region(8, 8))
		elif kind == "navy":
			var ship_tex: Texture2D = _tex_ship_cruiser if variant == 1 else _tex_ship_destroyer
			_draw_tex_proportional(ship_tex, pos, 0.26, flip_x)
		elif kind == "trade_ship":
			_draw_tex_proportional(_tex_ship_patrol, pos, 0.25, flip_x)
		else:
			draw_texture_rect_region(_unit_atlas, Rect2(pos - Vector2(dir_w * 0.5, 12), Vector2(dir_w, 24)), _tile_region(6, 7))

	# 3-B. 연기 궤적 파티클 렌더링
	for sp: Dictionary in _smoke_particles:
		var spos: Vector2 = sp["pos"]
		var alpha := clampf(float(sp["timer"]) / float(sp["max_timer"]), 0.0, 1.0)
		draw_texture_rect_region(_custom_atlas, Rect2(spos - Vector2(6, 6), Vector2(12, 12)), _tile_region(3, 1), Color(1, 1, 1, alpha * 0.85))

	# 3-C. 미사일/로켓/포탄 포물선 비행 렌더링
	for mp: Dictionary in _missile_projectiles:
		var p := float(mp["progress"])
		if p < 0.0 or p > 1.0:
			continue
		var from_p: Vector2 = mp["from"]
		var to_p: Vector2 = mp["to"]
		var arc_h := float(mp["arc"])
		var mpos := from_p.lerp(to_p, p) + Vector2(0.0, -sin(p * PI) * arc_h)
		var next_p := minf(1.0, p + 0.04)
		var next_pos := from_p.lerp(to_p, next_p) + Vector2(0.0, -sin(next_p * PI) * arc_h)
		var angle := (next_pos - mpos).angle()
		var sprite_col := 2 if str(mp["kind"]) == "shell" else 0
		draw_set_transform(mpos, angle, Vector2.ONE)
		draw_texture_rect_region(_custom_atlas, Rect2(Vector2(-10, -10), Vector2(20, 20)), _tile_region(sprite_col, 1))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4. 4프레임 픽셀 폭발 및 연기 이펙트
	for ex: Dictionary in _explosion_effects:
		var epos: Vector2 = ex["pos"]
		var max_t := float(ex.get("max_timer", 1.2))
		var progress := clampf(1.0 - (float(ex["timer"]) / max_t), 0.0, 0.99)
		var frame_idx := clampi(int(progress * 4.0), 0, 3)
		draw_texture_rect_region(_custom_atlas, Rect2(epos - Vector2(16, 16), Vector2(32, 32)), _tile_region(4 + frame_idx, 1))

	# 5. 문화 축제 & 평화 엔딩 픽셀 불꽃놀이 렌더링
	for fw: Dictionary in _fireworks_effects:
		var fpos: Vector2 = fw["pos"]
		var col: Color = fw["color"]
		var t_rem: float = fw["timer"]
		var progress := 1.0 - (t_rem / float(fw["max_timer"]))
		var radius := progress * 42.0
		for ray in range(12):
			var ang := (TAU / 12.0) * float(ray)
			var spark := fpos + Vector2(cos(ang), sin(ang)) * radius
			draw_rect(Rect2(spark - Vector2(2.5, 2.5), Vector2(5, 5)), col, true)


func _get_visible_world_rect(margin: float = 160.0) -> Rect2:
	var vp := get_viewport()
	if vp == null:
		return Rect2(-10000, -10000, 20000, 20000)
	var inv := get_canvas_transform().affine_inverse()
	var vr := vp.get_visible_rect()
	var tl := inv * vr.position
	var br := inv * (vr.position + vr.size)
	return Rect2(tl, br - tl).abs().grow(margin)


func _draw_tex_proportional(tex: Texture2D, center: Vector2, scale_factor: float, flip_x: bool = false, tint: Color = Color.WHITE) -> void:
	var sz := tex.get_size() * scale_factor
	var w := sz.x if not flip_x else -sz.x
	var top_left := Vector2(roundf(center.x - w * 0.5), roundf(center.y - sz.y * 0.5))
	draw_texture_rect(tex, Rect2(top_left, Vector2(w, sz.y)), false, tint)


func _tile_region(col: int, row: int) -> Rect2:
	return Rect2(float(col * 16), float(row * 16), 16.0, 16.0)


func _draw_sub_building(bpos: Vector2, bkind: String, archetype: int) -> void:
	var rect := Rect2(bpos - Vector2(11, 11), Vector2(22, 22))
	var row := 1
	match archetype:
		ThemeProfile.Archetype.TECH_TRADE:
			row = 2
		ThemeProfile.Archetype.INDUSTRY_WAR, ThemeProfile.Archetype.PROPAGANDA_REGIME:
			row = 3

	match bkind:
		"cottage":
			draw_texture_rect_region(_custom_atlas, rect, _tile_region(0, 2))
		"windmill":
			draw_texture_rect_region(_custom_atlas, rect, _tile_region(1, 2))
		"barn":
			draw_texture_rect_region(_custom_atlas, rect, _tile_region(2, 2))
		"school":
			draw_texture_rect_region(_custom_atlas, rect, _tile_region(5, 2))
		"harbor":
			draw_texture_rect_region(_custom_atlas, rect, _tile_region(7, 2))
		"factory":
			draw_texture_rect_region(_unit_atlas, rect, _tile_region(11, row))
		"radar":
			draw_texture_rect_region(_unit_atlas, rect, _tile_region(12, row))
		"bunker":
			draw_texture_rect_region(_unit_atlas, rect, _tile_region(5, 1))
		_:
			draw_texture_rect_region(_unit_atlas, rect, _tile_region(9, row))


func _draw_capital_landmark(cap: Vector2, nation: NationData) -> void:
	var row := 0
	if not nation.is_devastated_ruin:
		match nation.archetype:
			ThemeProfile.Archetype.AGRI_WELFARE:
				row = 1 # 초록
			ThemeProfile.Archetype.TECH_TRADE:
				row = 2 # 파랑
			ThemeProfile.Archetype.INDUSTRY_WAR, ThemeProfile.Archetype.PROPAGANDA_REGIME:
				row = 3 # 빨강

	var col := 8
	match nation.archetype:
		ThemeProfile.Archetype.AGRI_WELFARE:
			col = 9 # 마을/농업 회관
		ThemeProfile.Archetype.INDUSTRY_WAR:
			col = 11 # 군수 공장
		ThemeProfile.Archetype.TECH_TRADE:
			col = 12 # 레이더/기술 센터
		ThemeProfile.Archetype.PROPAGANDA_REGIME:
			col = 8 # 사령부 타워

	var snapped_cap := Vector2(roundf(cap.x), roundf(cap.y))
	draw_texture_rect_region(
		_unit_atlas,
		Rect2(snapped_cap - Vector2(16, 16), Vector2(32, 32)),
		_tile_region(col, row)
	)


func _pick_city_texture(nation: NationData, city_idx: int, style_idx: int) -> AtlasTexture:
	if _city_bank == null:
		return null
	if nation.is_devastated_ruin or nation.is_collapsed:
		if not _city_bank.ruined_buildings.is_empty():
			return _city_bank.ruined_buildings[(city_idx + style_idx) % _city_bank.ruined_buildings.size()]

	# 도시 번호 & 테마에 따라 1행(주거) / 2행(공공·상업) / 3행(산업·인프라) 골고루 배치
	if city_idx == 0 and not _city_bank.civic_buildings.is_empty():
		return _city_bank.civic_buildings[0] # 수도 시청/정부청사
	if nation.archetype == ThemeProfile.Archetype.INDUSTRY_WAR and (city_idx % 2 == 1) and not _city_bank.industrial_buildings.is_empty():
		return _city_bank.industrial_buildings[style_idx % _city_bank.industrial_buildings.size()]
	if (city_idx % 3 == 2) and not _city_bank.civic_buildings.is_empty():
		return _city_bank.civic_buildings[(1 + style_idx) % _city_bank.civic_buildings.size()] # 병원, 상점, 빌딩
	if (city_idx % 4 == 3) and not _city_bank.industrial_buildings.is_empty():
		return _city_bank.industrial_buildings[style_idx % _city_bank.industrial_buildings.size()]
	if not _city_bank.residential_buildings.is_empty():
		return _city_bank.residential_buildings[style_idx % _city_bank.residential_buildings.size()]
	return null
