class_name CityView
extends Control
## <잿빛 왕관> 고퀄리티 독립 풀 스크린 [내 도시 / 대상국 도시 페이지]
## - 9개 시가지 블록 구역화(Block Zoning: 석재 광장, 주거 블록, 상업 지구, 의료 지구, 산업 단지, 강변 공원) + 건물 진입로 연결
## - 9개 블록별 실시간 시가전 점령 오버레이 (점령군 기갑 차량 + 보병 초소 + 점령국 깃발 배지)
## - 하단 도크에서 군사 기지 증설 및 점령지 3대 통치 정책(강제 수탈 / 군사 기지화 / 평화 자치 반환) 즉시 실행

signal back_to_map_requested
signal open_skill_tree_requested
signal recruit_military_requested(unit_type: String)
signal occupation_policy_requested(target_id: int, policy_type: String)

const CITY_WORLD_SIZE: Vector2 = Vector2(1800.0, 1240.0)

var _char_bank: CharacterSpriteBank
var _city_bank: CitySpriteBank
var _extra_bank: CityExtraSpriteBank

## 해군 기지 & 함선 에셋
var _tex_pier_concrete: Texture2D = preload("res://assets/naval_assets/pier_concrete.png")
var _tex_naval_hq: Texture2D = preload("res://assets/naval_assets/naval_hq.png")
var _tex_naval_radar: Texture2D = preload("res://assets/naval_assets/naval_radar.png")
var _tex_naval_turret: Texture2D = preload("res://assets/naval_assets/naval_turret.png")
var _tex_ship_patrol: Texture2D = preload("res://assets/naval_assets/ship_patrol.png")
var _tex_submarine: Texture2D = preload("res://assets/naval_assets/submarine.png")
var _tex_ship_frigate: Texture2D = preload("res://assets/naval_assets/ship_frigate_light.png")
var _tex_ship_cruiser: Texture2D = preload("res://assets/naval_assets/ship_cruiser_blue.png")
var _tex_ship_carrier: Texture2D = preload("res://assets/naval_assets/ship_carrier.png")

## 공군 기지 & 항공기 에셋
var _tex_control_tower: Texture2D = preload("res://assets/air_assets/control_tower.png")
var _tex_hangar_jet: Texture2D = preload("res://assets/air_assets/hangar_jet.png")
var _tex_hangar_heli: Texture2D = preload("res://assets/air_assets/hangar_heli.png")
var _tex_air_hq: Texture2D = preload("res://assets/air_assets/air_hq.png")
var _tex_radar_truck: Texture2D = preload("res://assets/air_assets/radar_truck.png")
var _tex_sam_truck: Texture2D = preload("res://assets/air_assets/sam_truck.png")
var _tex_aa_gun: Texture2D = preload("res://assets/air_assets/aa_gun.png")
var _tex_fighter_camo: Texture2D = preload("res://assets/air_assets/fighter_camo.png")
var _tex_fighter_stealth: Texture2D = preload("res://assets/air_assets/fighter_stealth.png")
var _tex_bomber_stealth: Texture2D = preload("res://assets/air_assets/bomber_stealth.png")
var _tex_heli_attack: Texture2D = preload("res://assets/air_assets/heli_attack.png")

## 깔끔하게 개별 분리된 투명 PNG 군인/부상자 에셋
var _tex_soldiers_clean: Array[Texture2D] = [
	preload("res://assets/characters/soldier_0.png"),
	preload("res://assets/characters/soldier_1.png"),
	preload("res://assets/characters/soldier_2.png"),
	preload("res://assets/characters/soldier_3.png")
]
var _tex_wounded_clean: Array[Texture2D] = [
	preload("res://assets/characters/wounded_0.png"),
	preload("res://assets/characters/wounded_1.png"),
	preload("res://assets/characters/wounded_2.png")
]

var inspected_nation_id: int = 0
var _anim_time: float = 0.0
var _idle_redraw_accum: float = 0.0

## 도시 카메라 팬/줌
var _cam_offset: Vector2 = Vector2.ZERO
var _cam_zoom: float = 0.72
var _is_panning: bool = false
var _touch_points: Dictionary = {}
var _last_pinch_dist: float = 0.0

## 정적 배치 차량·잔디 디테일 및 동적 폭발/미사일 VFX
var _static_vehicles: Array[Dictionary] = []
var _grass_tufts: Array[Dictionary] = []
var _active_missiles: Array[Dictionary] = []
var _active_explosions: Array[Dictionary] = []

## 페이지 UI 노드
var _header_title_lbl: Label
var _header_stats_lbl: Label
var _canvas_area: Control
var _btn_rec_army: Button
var _btn_rec_navy: Button
var _btn_rec_air: Button
var _btn_exploit: Button
var _btn_garrison: Button
var _btn_liberate: Button

## 9개 시가지 블록 영역 정의 (0번 = 중앙 행정 시청 블록, 1~8번 = 주변 블록)
const CITY_BLOCKS: Array[Dictionary] = [
	{"id": 0, "name": "중앙 행정청 구역", "rect": Rect2(648, 36, 504, 322), "pave": Color("#948E82"), "border": Color("#6B655B")},
	{"id": 1, "name": "북서 주거 구역", "rect": Rect2(44, 36, 496, 322), "pave": Color("#629657"), "border": Color("#4A7840")},
	{"id": 2, "name": "북동 업무·비행장 구역", "rect": Rect2(1260, 36, 496, 322), "pave": Color("#6A8E62"), "border": Color("#4D6E46")},
	{"id": 3, "name": "서부 의료·복지 구역", "rect": Rect2(44, 460, 496, 270), "pave": Color("#888C86"), "border": Color("#5E635D")},
	{"id": 4, "name": "도심 상업·중앙공원 구역", "rect": Rect2(648, 460, 504, 270), "pave": Color("#9A9284"), "border": Color("#6E675C")},
	{"id": 5, "name": "동부 아파트 단지", "rect": Rect2(1260, 460, 496, 270), "pave": Color("#7F857D"), "border": Color("#585E56")},
	{"id": 6, "name": "남서 항만·주거 구역", "rect": Rect2(44, 832, 496, 224), "pave": Color("#639458"), "border": Color("#4A7541")},
	{"id": 7, "name": "남부 강변 센트럴파크", "rect": Rect2(648, 832, 504, 224), "pave": Color("#5B9854"), "border": Color("#44783E")},
	{"id": 8, "name": "남동 중공업·발전 단지", "rect": Rect2(1260, 832, 496, 224), "pave": Color("#7A7872"), "border": Color("#54524D")}
]

## 9개 블록 내부에 정확히 안착하는 16개 도시 건물 슬롯 & 도로 연결 진입로 방향
const BUILDING_SLOTS: Array[Vector2] = [
	# --- 기본 도시 8개 핵심 건물 ---
	Vector2(900.0, 145.0),   # 0. 중상 블록 중앙: 시청/정부청사
	Vector2(140.0, 145.0),   # 1. 북서 블록 좌: 타운하우스
	Vector2(1650.0, 145.0),  # 2. 북동 블록 우: 고층 오피스 빌딩
	Vector2(285.0, 585.0),   # 3. 중서 블록 중: 병원
	Vector2(1045.0, 585.0),  # 4. 도심 중앙 우: 상점가(SHOP)
	Vector2(1510.0, 585.0),  # 5. 중동 블록 중: 아파트 1
	Vector2(140.0, 945.0),   # 6. 남서 블록 좌: 단독주택
	Vector2(1360.0, 945.0),  # 7. 남동 블록 좌: 산업 공장
	# --- 경제 성장 시 추가 확장되는 8개 건물 (9~16) ---
	Vector2(305.0, 145.0),   # 8. 북서 블록 중: 주택 2
	Vector2(1360.0, 145.0),  # 9. 북동 블록 좌: 아파트 2
	Vector2(1345.0, 585.0),  # 10. 중동 블록 좌: 타운하우스 2
	Vector2(305.0, 945.0),   # 11. 남서 블록 중: 주택 3
	Vector2(1675.0, 945.0),  # 12. 남동 블록 우: 물류 창고
	Vector2(1520.0, 945.0),  # 13. 남동 블록 중: 급수탑
	Vector2(1675.0, 585.0),  # 14. 중동 블록 우: 고층 아파트
	Vector2(1055.0, 260.0)   # 15. 중상 블록 우하: 발전소/변전소
]


func _ready() -> void:
	visible = false
	z_index = 40
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_char_bank = CharacterSpriteBank.new()
	_char_bank.load_and_slice()
	_city_bank = CitySpriteBank.new()
	_city_bank.load_and_slice()
	_extra_bank = CityExtraSpriteBank.new()
	_extra_bank.load_all()

	_init_static_vehicles()
	_init_grass_details()
	_build_page_chrome()


func _build_page_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#121915")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	_canvas_area = Control.new()
	_canvas_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas_area.clip_contents = true
	_canvas_area.draw.connect(_on_draw_city_canvas)
	_canvas_area.gui_input.connect(_on_canvas_gui_input)
	add_child(_canvas_area)

	# 상단 모던 픽셀 헤더 바
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = 12
	top_bar.offset_right = -12
	top_bar.offset_top = 10
	top_bar.offset_bottom = 62
	var top_style := StyleBoxFlat.new()
	top_style.bg_color = Color("#18202C")
	top_style.border_color = Color("#475569")
	top_style.set_border_width_all(2)
	top_style.set_corner_radius_all(6)
	top_style.content_margin_left = 14
	top_style.content_margin_right = 14
	top_style.content_margin_top = 6
	top_style.content_margin_bottom = 6
	top_bar.add_theme_stylebox_override("panel", top_style)
	add_child(top_bar)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 14)
	top_bar.add_child(top_hbox)

	var back_btn := Button.new()
	back_btn.text = "← 대륙 맵으로 돌아가기"
	back_btn.custom_minimum_size = Vector2(185, 34)
	_style_btn(back_btn, Color("#10B981"), Color("#047857"), Color("#FFFFFF"))
	back_btn.pressed.connect(func():
		close_city_view()
		back_to_map_requested.emit()
	)
	top_hbox.add_child(back_btn)

	_header_title_lbl = Label.new()
	_header_title_lbl.add_theme_color_override("font_color", Color("#FBBF24"))
	_header_title_lbl.add_theme_font_size_override("font_size", 16)
	top_hbox.add_child(_header_title_lbl)

	_header_stats_lbl = Label.new()
	_header_stats_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_stats_lbl.add_theme_color_override("font_color", Color("#F1F5F9"))
	_header_stats_lbl.add_theme_font_size_override("font_size", 14)
	top_hbox.add_child(_header_stats_lbl)

	# 하단 도시 관리 & 점령 통치 독(Dock)
	var bottom_bar := PanelContainer.new()
	bottom_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_bar.offset_left = 40
	bottom_bar.offset_right = -40
	bottom_bar.offset_top = -62
	bottom_bar.offset_bottom = -10
	var bot_style := StyleBoxFlat.new()
	bot_style.bg_color = Color("#18202C")
	bot_style.border_color = Color("#475569")
	bot_style.set_border_width_all(2)
	bot_style.set_corner_radius_all(6)
	bot_style.content_margin_left = 12
	bot_style.content_margin_right = 12
	bot_style.content_margin_top = 6
	bot_style.content_margin_bottom = 6
	bottom_bar.add_theme_stylebox_override("panel", bot_style)
	add_child(bottom_bar)

	var bot_scroll := ScrollContainer.new()
	bot_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bot_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	bot_scroll.custom_minimum_size = Vector2(0, 40)
	bottom_bar.add_child(bot_scroll)

	var bot_hbox := HBoxContainer.new()
	bot_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_hbox.add_theme_constant_override("separation", 8)
	bot_scroll.add_child(bot_hbox)

	_btn_rec_army = Button.new()
	_btn_rec_army.text = "🛡️ +육군기지(50G)"
	_style_btn(_btn_rec_army, Color("#334155"), Color("#64748B"), Color("#F8FAFC"))
	_btn_rec_army.pressed.connect(func(): recruit_military_requested.emit("army"))
	bot_hbox.add_child(_btn_rec_army)

	_btn_rec_navy = Button.new()
	_btn_rec_navy.text = "⚓ +해군항구(65G)"
	_style_btn(_btn_rec_navy, Color("#1E3A5F"), Color("#3B82F6"), Color("#EFF6FF"))
	_btn_rec_navy.pressed.connect(func(): recruit_military_requested.emit("navy"))
	bot_hbox.add_child(_btn_rec_navy)

	_btn_rec_air = Button.new()
	_btn_rec_air.text = "✈️ +공군비행장(95G)"
	_style_btn(_btn_rec_air, Color("#312E81"), Color("#6366F1"), Color("#EEF2FF"))
	_btn_rec_air.pressed.connect(func(): recruit_military_requested.emit("air_force"))
	bot_hbox.add_child(_btn_rec_air)

	bot_hbox.add_child(VSeparator.new())

	# 점령지 3대 통치 정책 버튼 (전쟁으로 점령한 구역이 있을 때만 활성화)
	_btn_exploit = Button.new()
	_btn_exploit.text = "💰 점령지 수탈(+골드/저항↑)"
	_style_btn(_btn_exploit, Color("#7F1D1D"), Color("#EF4444"), Color("#FEF2F2"))
	_btn_exploit.pressed.connect(func():
		var tid := _get_effective_occupation_target()
		if tid >= 0:
			occupation_policy_requested.emit(tid, "exploit")
	)
	bot_hbox.add_child(_btn_exploit)

	_btn_garrison = Button.new()
	_btn_garrison.text = "🪖 점령지 기지화(55G/육군+6)"
	_style_btn(_btn_garrison, Color("#78350F"), Color("#F59E0B"), Color("#FFFBEB"))
	_btn_garrison.pressed.connect(func():
		var tid := _get_effective_occupation_target()
		if tid >= 0:
			occupation_policy_requested.emit(tid, "garrison")
	)
	bot_hbox.add_child(_btn_garrison)

	_btn_liberate = Button.new()
	_btn_liberate.text = "🕊️ 평화 자치 반환(행복+15%)"
	_style_btn(_btn_liberate, Color("#065F46"), Color("#10B981"), Color("#ECFDF5"))
	_btn_liberate.pressed.connect(func():
		var tid := _get_effective_occupation_target()
		if tid >= 0:
			occupation_policy_requested.emit(tid, "liberate")
	)
	bot_hbox.add_child(_btn_liberate)

	# 모바일용 플로팅 줌 + / - 버튼
	var zoom_box := VBoxContainer.new()
	zoom_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	zoom_box.offset_left = 14
	zoom_box.offset_right = 56
	zoom_box.offset_top = -160
	zoom_box.offset_bottom = -74
	zoom_box.add_theme_constant_override("separation", 6)
	add_child(zoom_box)

	var z_in := Button.new()
	z_in.text = "＋"
	z_in.custom_minimum_size = Vector2(40, 40)
	_style_btn(z_in, Color("#1E293B"), Color("#64748B"), Color("#F8FAFC"))
	z_in.pressed.connect(func(): _zoom_city_at(size * 0.5, _cam_zoom + 0.16))
	zoom_box.add_child(z_in)

	var z_out := Button.new()
	z_out.text = "－"
	z_out.custom_minimum_size = Vector2(40, 40)
	_style_btn(z_out, Color("#1E293B"), Color("#64748B"), Color("#F8FAFC"))
	z_out.pressed.connect(func(): _zoom_city_at(size * 0.5, _cam_zoom - 0.16))
	zoom_box.add_child(z_out)

	bot_hbox.add_child(VSeparator.new())

	var btn_skill := Button.new()
	btn_skill.text = "📜 스킬트리"
	_style_btn(btn_skill, Color("#3B2F2F"), Color("#D97706"), Color("#FEF3C7"))
	btn_skill.pressed.connect(func(): open_skill_tree_requested.emit())
	bot_hbox.add_child(btn_skill)

	var btn_reset_cam := Button.new()
	btn_reset_cam.text = "🔍 전체화면"
	_style_btn(btn_reset_cam, Color("#334155"), Color("#64748B"), Color("#F8FAFC"))
	btn_reset_cam.pressed.connect(_reset_city_camera)
	bot_hbox.add_child(btn_reset_cam)


func _style_btn(btn: Button, bg_col: Color, border_col: Color, text_col: Color) -> void:
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_font_size_override("font_size", 12)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	btn.add_theme_color_override("font_disabled_color", Color("#64748B"))
	btn.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = bg_col.lightened(0.10)
	btn.add_theme_stylebox_override("hover", sb_h)
	var sb_d := sb.duplicate() as StyleBoxFlat
	sb_d.bg_color = Color("#1E293B")
	sb_d.border_color = Color("#334155")
	btn.add_theme_stylebox_override("disabled", sb_d)


func open_for_nation(nation_id: int) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inspected_nation_id = nation_id
	visible = true
	_reset_city_camera()
	_init_static_vehicles()
	_refresh_header()
	if _canvas_area:
		_canvas_area.queue_redraw()


func refresh_live_view() -> void:
	if not visible:
		return
	_refresh_header()
	if _canvas_area:
		_canvas_area.queue_redraw()


func close_city_view() -> void:
	visible = false


func _reset_city_camera() -> void:
	var view_sz := size if size.x > 100.0 else Vector2(1440.0, 900.0)
	_cam_zoom = clampf(minf(view_sz.x / CITY_WORLD_SIZE.x, (view_sz.y - 120.0) / CITY_WORLD_SIZE.y) * 0.98, 0.55, 1.25)
	_cam_offset = Vector2((view_sz.x - CITY_WORLD_SIZE.x * _cam_zoom) * 0.5, 68.0 + ((view_sz.y - 138.0) - CITY_WORLD_SIZE.y * _cam_zoom) * 0.5)
	if _canvas_area:
		_canvas_area.queue_redraw()


func trigger_bombardment_vfx() -> void:
	if not visible:
		return
	for i in range(4):
		var target_pt := Vector2(
			randf_range(CITY_WORLD_SIZE.x * 0.12, CITY_WORLD_SIZE.x * 0.88),
			randf_range(CITY_WORLD_SIZE.y * 0.15, CITY_WORLD_SIZE.y * 0.78)
		)
		_active_missiles.append({
			"from": Vector2(target_pt.x - 180.0, -50.0 - float(i) * 60.0),
			"to": target_pt,
			"progress": -float(i) * 0.22,
			"speed": 1.35
		})


func _init_grass_details() -> void:
	_grass_tufts.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 98765
	for _i in range(180):
		_grass_tufts.append({
			"pos": Vector2(rng.randf_range(20.0, CITY_WORLD_SIZE.x - 20.0), rng.randf_range(20.0, 1060.0)),
			"kind": rng.randi_range(0, 2)
		})


func _init_static_vehicles() -> void:
	_static_vehicles.clear()
	var h_roads := [409.0, 781.0]
	var idx := 0
	for ry: float in h_roads:
		for x_pos: float in [150.0, 410.0, 770.0, 1030.0, 1380.0, 1650.0]:
			var lane_offset := 14.0 if (idx % 2 == 0) else -14.0
			_static_vehicles.append({
				"pos": Vector2(x_pos, ry + lane_offset),
				"flip": (idx % 2 == 1),
				"variant": idx
			})
			idx += 1

	_static_vehicles.append({"pos": Vector2(452.0, 565.0), "flip": false, "variant": 6})
	_static_vehicles.append({"pos": Vector2(478.0, 602.0), "flip": true, "variant": 10})


func _on_canvas_gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_points[st.index] = st.position
		else:
			_touch_points.erase(st.index)
		if _touch_points.size() < 2:
			_last_pinch_dist = 0.0
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touch_points[sd.index] = sd.position
		if _touch_points.size() == 1:
			_cam_offset += sd.relative
			_canvas_area.queue_redraw()
		elif _touch_points.size() >= 2:
			var keys := _touch_points.keys()
			var p1: Vector2 = _touch_points[keys[0]]
			var p2: Vector2 = _touch_points[keys[1]]
			var dist := p1.distance_to(p2)
			if _last_pinch_dist > 10.0:
				_zoom_city_at((p1 + p2) * 0.5, _cam_zoom * (dist / _last_pinch_dist))
			_last_pinch_dist = dist
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_city_at(mb.position, _cam_zoom + 0.10)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_city_at(mb.position, _cam_zoom - 0.10)
	elif event is InputEventMouseMotion and _is_panning:
		if not _touch_points.is_empty():
			return
		var mm := event as InputEventMouseMotion
		_cam_offset += mm.relative
		_canvas_area.queue_redraw()


func _zoom_city_at(mouse_local: Vector2, new_zoom: float) -> void:
	var clamped := clampf(new_zoom, 0.45, 1.65)
	var world_before := (mouse_local - _cam_offset) / _cam_zoom
	_cam_zoom = clamped
	_cam_offset = mouse_local - world_before * _cam_zoom
	_canvas_area.queue_redraw()


func _refresh_header() -> void:
	if not GameManager.nations.has(inspected_nation_id):
		return
	var nation: NationData = GameManager.nations[inspected_nation_id]
	var is_ruin := nation.is_devastated_ruin or nation.is_collapsed
	var is_war := nation.is_at_war()
	var lost_blocks := nation.get_lost_city_blocks_count()
	var occ_str := (" | 🏴 피점령 %d/9구역" % lost_blocks) if lost_blocks > 0 else ""
	var state_str := "🔥 폐허" if is_ruin else ("⚔️ 전시" if is_war else "🌿 평화")
	_header_title_lbl.text = "🏙️ [%s] (%s) — 발전 %d/16 | %s%s" % [
		nation.nation_name,
		nation.theme_profile.theme_name if nation.theme_profile else "기본",
		nation.get_target_city_count(),
		state_str,
		occ_str
	]
	_header_stats_lbl.text = "👥인구 %d  |  💰골드 %dG  |  😊행복 %d%%  |  🛡️육%d/해%d/공%d  |  ⭐PP %d" % [
		nation.population,
		nation.gold,
		int(round(nation.get_displayed_happiness())),
		nation.army_power,
		nation.navy_power,
		nation.air_force_power,
		nation.policy_points
	]

	# 점령 통치 버튼은 현재 도시 또는 내가 점령 중인 타국이 있을 때 활성화!
	var local_id := GameManager.local_player_nation_id
	var local_n := GameManager.get_local_nation()
	if _btn_rec_army:
		_btn_rec_army.text = "🛡️ +육군기지(%dG)" % GameManager.get_recruit_cost(local_n, "army")
	if _btn_rec_navy:
		_btn_rec_navy.text = "⚓ +해군항구(%dG)" % GameManager.get_recruit_cost(local_n, "navy")
		_btn_rec_navy.disabled = not local_n.is_coastal
	if _btn_rec_air:
		_btn_rec_air.text = "✈️ +공군비행장(%dG)" % GameManager.get_recruit_cost(local_n, "air_force")
		_btn_rec_air.disabled = not local_n.has_skill("mil_force_2")
	var occ_tid := _get_effective_occupation_target()
	var can_occ := (occ_tid >= 0)
	var occ_name := (GameManager.nations[occ_tid] as NationData).nation_name if (can_occ and GameManager.nations.has(occ_tid)) else ""
	if _btn_exploit:
		var cd := float(local_n.exploit_cooldowns.get(occ_tid, 0.0)) if can_occ else 0.0
		_btn_exploit.disabled = (not can_occ) or (cd > 0.0)
		if can_occ and cd > 0.0:
			_btn_exploit.text = "💰 %s 수탈(%ds)" % [occ_name, int(ceil(cd))]
		elif can_occ:
			_btn_exploit.text = "💰 %s 수탈" % occ_name
		else:
			_btn_exploit.text = "💰 점령지 수탈(미점령)"
	if _btn_garrison:
		_btn_garrison.disabled = not can_occ
		_btn_garrison.text = ("🪖 %s 기지화(55G)" % occ_name) if can_occ else "🪖 점령지 기지화(미점령)"
	if _btn_liberate:
		_btn_liberate.disabled = not can_occ
		_btn_liberate.text = ("🕊️ %s 자치반환" % occ_name) if can_occ else "🕊️ 평화 자치 반환(미점령)"


func _get_effective_occupation_target() -> int:
	var local_id := GameManager.local_player_nation_id
	if GameManager.can_use_occupation_policy(local_id, inspected_nation_id):
		return inspected_nation_id
	if inspected_nation_id == local_id:
		return GameManager.get_first_occupied_target_id(local_id)
	return -1


func _process(delta: float) -> void:
	if not visible:
		return
	var scaled_delta := delta * GameManager.speed_multiplier if not GameManager.is_teacher_paused else 0.0
	_anim_time += scaled_delta if scaled_delta > 0.0 else delta * 0.25

	if scaled_delta > 0.0:
		for i in range(_active_missiles.size() - 1, -1, -1):
			var m: Dictionary = _active_missiles[i]
			m["progress"] = float(m["progress"]) + float(m["speed"]) * scaled_delta
			if float(m["progress"]) >= 1.0:
				_active_explosions.append({"pos": m["to"], "timer": 0.9, "max": 0.9})
				_active_missiles.remove_at(i)

		for i in range(_active_explosions.size() - 1, -1, -1):
			var ex: Dictionary = _active_explosions[i]
			ex["timer"] = float(ex["timer"]) - scaled_delta
			if float(ex["timer"]) <= 0.0:
				_active_explosions.remove_at(i)

	var has_active_fx := (not _active_missiles.is_empty()) or (not _active_explosions.is_empty())
	if has_active_fx:
		_idle_redraw_accum = 0.0
		_refresh_header()
		_canvas_area.queue_redraw()
	else:
		_idle_redraw_accum += delta
		if _idle_redraw_accum >= 0.10:
			_idle_redraw_accum = 0.0
			_refresh_header()
			_canvas_area.queue_redraw()


func _on_draw_city_canvas() -> void:
	if not GameManager.nations.has(inspected_nation_id):
		return
	var nation: NationData = GameManager.nations[inspected_nation_id]
	var is_ruin := nation.is_devastated_ruin or nation.is_collapsed
	var is_war := nation.is_at_war()

	_canvas_area.draw_set_transform(_cam_offset, 0.0, Vector2(_cam_zoom, _cam_zoom))

	var w := CITY_WORLD_SIZE.x
	var h := CITY_WORLD_SIZE.y

	# 1. 차분하고 깊이감 있는 도시 외곽 잔디 베이스
	var ground_col := Color("#4B7F46")
	if is_ruin:
		ground_col = Color("#2D2B29")
	elif is_war:
		ground_col = Color("#5C503E")
	_canvas_area.draw_rect(Rect2(Vector2.ZERO, CITY_WORLD_SIZE), ground_col, true)

	for gt: Dictionary in _grass_tufts:
		var gp: Vector2 = gt["pos"]
		var k: int = gt["kind"]
		var col := Color("#3E6B3A") if k == 0 else Color("#599153")
		if is_ruin:
			col = Color("#23211F")
		_canvas_area.draw_rect(Rect2(gp, Vector2(4, 4)), col, true)

	# 2. 9개 시가지 블록 구역화 지반 (Block Zoning) & 도로 연결 보도블록
	_draw_zoned_blocks(nation, is_ruin)

	# 3. 도로망 · 강 · 다리 · 공원 조경
	_draw_city_roads_and_parks(w, h, is_ruin)

	# 4. 도시 건물 (건물 진입로 + 그림자 + 16구역 건물)
	_draw_city_buildings(nation, is_ruin)

	# 5. 육·해·공 군사 기지
	_draw_military_bases(nation, is_ruin)

	# 6. 도로 위 정차 차량
	_draw_city_vehicles(is_ruin, is_war)

	# 7. 9개 블록별 실시간 시가전 점령 오버레이 (점령군 기갑·보병·국기 배지)
	_draw_block_occupation_overlays(nation)

	# 8. 폐허 화염·연기 & 미사일·폭발 VFX
	_draw_city_vfx(nation, is_ruin)

	_canvas_area.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_zoned_blocks(nation: NationData, is_ruin: bool) -> void:
	for b_info: Dictionary in CITY_BLOCKS:
		var r: Rect2 = b_info["rect"]
		var pave_col: Color = b_info["pave"]
		var border_col: Color = b_info["border"]
		if is_ruin:
			pave_col = pave_col.darkened(0.45)
			border_col = Color("#2A2826")
		# 블록 외곽 연석(Curb) 테두리와 내부 지반
		_canvas_area.draw_rect(r.grow(6.0), Color("#7D7970") if not is_ruin else Color("#3A3734"), true)
		_canvas_area.draw_rect(r, pave_col, true)
		_canvas_area.draw_rect(r, border_col, false, 2.5)


func _draw_city_roads_and_parks(w: float, h: float, is_ruin: bool) -> void:
	if _extra_bank == null or _extra_bank.road_tiles.is_empty():
		return

	var h_roads := [409.0, 781.0]
	var v_roads := [594.0, 1206.0]
	var tile_sz := 80.0

	# 남쪽 강물 (y = 1078 ~ 1240)
	var river_y := 1078.0
	_canvas_area.draw_rect(Rect2(0, river_y - 10.0, w, 10.0), Color("#8A847A") if not is_ruin else Color("#3E3B38"), true)
	_canvas_area.draw_rect(Rect2(0, river_y, w, h - river_y), Color("#345E80") if not is_ruin else Color("#24323B"), true)
	for wx in range(24, int(w), 64):
		_canvas_area.draw_line(Vector2(float(wx), river_y + 38.0), Vector2(float(wx) + 22.0, river_y + 38.0), Color("#6290B5"), 2.5)
		_canvas_area.draw_line(Vector2(float(wx) + 28.0, river_y + 92.0), Vector2(float(wx) + 48.0, river_y + 92.0), Color("#6290B5"), 2.5)

	# 도로 아래 연속 보도(Sidewalk) 베이스를 먼저 깔아 타일 이음새를 100% 매끄럽게 연결
	var sidewalk_col := Color("#9E9A90") if not is_ruin else Color("#45423E")
	for ry: float in h_roads:
		_canvas_area.draw_rect(Rect2(0, ry - 43.0, w, 86.0), sidewalk_col, true)
	for rx: float in v_roads:
		_canvas_area.draw_rect(Rect2(rx - 43.0, 0, 86.0, river_y), sidewalk_col, true)

	# 가로 도로 2줄
	var h_road_tex := _extra_bank.road_tiles[0]
	var cols_r := int(ceil(w / tile_sz)) + 1
	for ry: float in h_roads:
		for c in range(cols_r):
			_canvas_area.draw_texture_rect(h_road_tex, Rect2(float(c) * tile_sz, ry - tile_sz * 0.5, tile_sz + 1.0, tile_sz), false)

	# 세로 도로 2줄
	var v_road_tex := _extra_bank.road_tiles[mini(1, _extra_bank.road_tiles.size() - 1)]
	var rows_r := int(ceil(river_y / tile_sz)) + 1
	for rx: float in v_roads:
		for r in range(rows_r):
			_canvas_area.draw_texture_rect(v_road_tex, Rect2(rx - tile_sz * 0.5, float(r) * tile_sz, tile_sz, tile_sz + 1.0), false)

	# 4개 교차로
	var cross_idx := 5 if (is_ruin and _extra_bank.road_tiles.size() > 5) else mini(4, _extra_bank.road_tiles.size() - 1)
	for ry: float in h_roads:
		for rx: float in v_roads:
			_canvas_area.draw_texture_rect(_extra_bank.road_tiles[cross_idx], Rect2(rx - tile_sz * 0.5, ry - tile_sz * 0.5, tile_sz, tile_sz), false)

	# 가로 도로 변 가로수
	if not is_ruin:
		for ry: float in h_roads:
			for tx in range(75, int(w) - 40, 140):
				if absf(float(tx) - 594.0) < 65.0 or absf(float(tx) - 1206.0) < 65.0:
					continue
				_canvas_area.draw_circle(Vector2(float(tx) + 2.0, ry - 45.0), 11.0, Color(0, 0, 0, 0.22))
				_canvas_area.draw_circle(Vector2(float(tx), ry - 48.0), 11.0, Color("#2D5A2C"))
				_canvas_area.draw_circle(Vector2(float(tx) - 2.0, ry - 51.0), 7.5, Color("#4C8A42"))

	# 남쪽 강 다리 2개
	if not _extra_bank.bridge_tiles.is_empty():
		for rx: float in v_roads:
			if is_ruin and _extra_bank.bridge_tiles.size() > 2:
				_canvas_area.draw_texture_rect(_extra_bank.bridge_tiles[2], Rect2(rx - tile_sz * 0.65, river_y - 24.0, tile_sz * 1.3, tile_sz * 1.25), false)
			elif _extra_bank.bridge_tiles.size() > 1:
				_canvas_area.draw_texture_rect(_extra_bank.bridge_tiles[1], Rect2(rx - tile_sz * 0.55, river_y - 24.0, tile_sz * 1.1, tile_sz * 1.25), false)

	# 도심 광장 & 주차장 (외곽 검은 테두리가 트리밍된 깔끔한 타일)
	if not _extra_bank.plaza_tiles.is_empty():
		var plaza_spots := [
			{"pos": Vector2(900.0, 285.0), "idx": 1},
			{"pos": Vector2(455.0, 585.0), "idx": 2},
			{"pos": Vector2(900.0, 665.0), "idx": 1}
		]
		for ps: Dictionary in plaza_spots:
			var pt_idx := (_extra_bank.plaza_tiles.size() - 1) if is_ruin else mini(int(ps["idx"]), _extra_bank.plaza_tiles.size() - 1)
			_canvas_area.draw_texture_rect(_extra_bank.plaza_tiles[pt_idx], Rect2((ps["pos"] as Vector2) - Vector2(54, 54), Vector2(108, 108)), false)

	# 공원 타일 (외곽 검은 테두리 제거 + 112x112 넉넉한 스케일)
	if not _extra_bank.park_tiles.is_empty():
		var park_spots := [
			{"pos": Vector2(455.0, 150.0), "idx": 4},
			{"pos": Vector2(220.0, 280.0), "idx": 1},
			{"pos": Vector2(735.0, 150.0), "idx": 2},
			{"pos": Vector2(1065.0, 150.0), "idx": 1},
			{"pos": Vector2(130.0, 585.0), "idx": 2},
			{"pos": Vector2(745.0, 585.0), "idx": 3},
			{"pos": Vector2(900.0, 555.0), "idx": 4},
			{"pos": Vector2(755.0, 945.0), "idx": 2},
			{"pos": Vector2(900.0, 945.0), "idx": 3},
			{"pos": Vector2(1045.0, 945.0), "idx": 1},
			{"pos": Vector2(455.0, 945.0), "idx": 4}
		]
		for pk: Dictionary in park_spots:
			var p_idx := (_extra_bank.park_tiles.size() - 1) if is_ruin else mini(int(pk["idx"]), _extra_bank.park_tiles.size() - 1)
			var p_rect := Rect2((pk["pos"] as Vector2) - Vector2(54, 54), Vector2(108, 108))
			_canvas_area.draw_rect(p_rect.grow(3.0), Color("#6E6A60") if not is_ruin else Color("#383532"), false, 2.0)
			_canvas_area.draw_texture_rect(_extra_bank.park_tiles[p_idx], p_rect, false)


func _draw_city_buildings(nation: NationData, is_ruin: bool) -> void:
	if _city_bank == null or _city_bank.residential_buildings.is_empty():
		return
	var city_cnt := mini(nation.get_target_city_count(), BUILDING_SLOTS.size())
	var pave_driveway := Color("#8C867B") if not is_ruin else Color("#423F3C")

	for i in range(city_cnt):
		var pos := BUILDING_SLOTS[i]
		# 건물 입구에서 가까운 가로 도로 쪽으로 보도블록 진입로(Driveway) 연결
		var target_road_y := 366.0 if pos.y < 380.0 else (738.0 if pos.y < 760.0 else 824.0)
		var min_y := minf(pos.y + 20.0, target_road_y)
		var max_y := maxf(pos.y + 20.0, target_road_y)
		_canvas_area.draw_rect(Rect2(pos.x - 18.0, min_y, 36.0, max_y - min_y), pave_driveway, true)

		var tex: AtlasTexture = null
		if is_ruin and not _city_bank.ruined_buildings.is_empty():
			tex = _city_bank.ruined_buildings[i % _city_bank.ruined_buildings.size()]
		elif i == 0 and not _city_bank.civic_buildings.is_empty():
			tex = _city_bank.civic_buildings[0]
		elif i == 2 and not _city_bank.civic_buildings.is_empty():
			tex = _city_bank.civic_buildings[mini(2, _city_bank.civic_buildings.size() - 1)]
		elif i == 3 and not _city_bank.civic_buildings.is_empty():
			tex = _city_bank.civic_buildings[mini(1, _city_bank.civic_buildings.size() - 1)]
		elif i == 4 and not _city_bank.civic_buildings.is_empty():
			tex = _city_bank.civic_buildings[mini(3, _city_bank.civic_buildings.size() - 1)]
		elif (i == 7 or i == 12 or i == 13 or i == 15) and not _city_bank.industrial_buildings.is_empty():
			tex = _city_bank.industrial_buildings[(i - 7) % _city_bank.industrial_buildings.size()]
		else:
			tex = _city_bank.residential_buildings[i % _city_bank.residential_buildings.size()]

		if tex != null:
			var t_sz := tex.get_size()
			var target_h := 134.0 if i == 0 else 108.0
			var sc := target_h / maxf(1.0, t_sz.y)
			var draw_sz := Vector2(t_sz.x * sc, t_sz.y * sc)
			var draw_rect := Rect2(pos - Vector2(draw_sz.x * 0.5, draw_sz.y * 0.55), draw_sz)
			# 건물 바닥 석재 패드 & 그림자
			_canvas_area.draw_rect(Rect2(pos - Vector2(draw_sz.x * 0.54, -draw_sz.y * 0.12), Vector2(draw_sz.x * 1.08, draw_sz.y * 0.36)), Color("#7A756C") if not is_ruin else Color("#383532"), true)
			_canvas_area.draw_rect(Rect2(draw_rect.position + Vector2(7, draw_sz.y * 0.72), Vector2(draw_sz.x - 4, draw_sz.y * 0.30)), Color(0, 0, 0, 0.28), true)
			_canvas_area.draw_texture_rect(tex, draw_rect, false)


## 9개 시가지 블록별 실시간 시가전 점령 오버레이 (점령국 기갑 차량 + 보병 초소 + 점령 배지)
func _draw_block_occupation_overlays(nation: NationData) -> void:
	if nation.city_blocks_owner.size() < 9:
		return
	var font := ThemeDB.fallback_font

	for b_idx in range(9):
		var owner_id: int = nation.city_blocks_owner[b_idx]
		if owner_id == nation.nation_id or not GameManager.nations.has(owner_id):
			continue
		var occupier: NationData = GameManager.nations[owner_id]
		var b_info: Dictionary = CITY_BLOCKS[b_idx]
		var r: Rect2 = b_info["rect"]
		var is_my_occupation := (owner_id == GameManager.local_player_nation_id)

		# 점령 구역 반투명 컬러 오버레이 & 경계 테두리
		var zone_col := Color(0.95, 0.75, 0.15, 0.16) if is_my_occupation else Color(0.90, 0.20, 0.20, 0.18)
		var line_col := Color("#FBBF24") if is_my_occupation else Color("#EF4444")
		_canvas_area.draw_rect(r, zone_col, true)
		_canvas_area.draw_rect(r, line_col, false, 4.0)

		# 점령군 주둔 기갑 차량 & 보병 초소 렌더링
		var outpost_pos := r.position + Vector2(r.size.x * 0.5, r.size.y - 34.0)
		if _extra_bank != null and not _extra_bank.military_vehicles.is_empty():
			var tank_tex := _extra_bank.military_vehicles[b_idx % _extra_bank.military_vehicles.size()]
			_draw_tex_fit(tank_tex, outpost_pos + Vector2(-42, 0), 34.0, Color.WHITE)
		if not _tex_soldiers_clean.is_empty():
			_draw_tex_fit(_tex_soldiers_clean[0], outpost_pos + Vector2(12, 0), 30.0, Color.WHITE)
			_draw_tex_fit(_tex_soldiers_clean[1], outpost_pos + Vector2(36, 0), 30.0, Color.WHITE)

		# 점령군 배지
		var tag_text := "🏴 [%s군 점령: %s]" % [occupier.nation_name, str(b_info["name"])]
		var tag_w := 240.0
		var tag_rect := Rect2(r.position + Vector2(12, 10), Vector2(tag_w, 26))
		_canvas_area.draw_rect(tag_rect, Color(0.09, 0.11, 0.16, 0.92), true)
		_canvas_area.draw_rect(tag_rect, line_col, false, 2.0)
		_canvas_area.draw_string(font, tag_rect.position + Vector2(10, 18), tag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, line_col)


func _draw_military_bases(nation: NationData, is_ruin: bool) -> void:
	var tint := Color(0.55, 0.52, 0.50, 1.0) if is_ruin else Color.WHITE
	var font := ThemeDB.fallback_font

	# 1. 공군 기지
	var air_center := Vector2(1515.0, 285.0)
	if nation.air_force_power > 0 or nation.has_skill("mil_force_2"):
		_canvas_area.draw_rect(Rect2(air_center + Vector2(-190, -32), Vector2(380, 64)), Color("#3B4046"), true)
		_canvas_area.draw_rect(Rect2(air_center + Vector2(-190, -32), Vector2(380, 64)), Color("#1D2024"), false, 2.0)
		_canvas_area.draw_dashed_line(air_center + Vector2(-175, 0), air_center + Vector2(175, 0), Color("#E5E8EB"), 3.0, 12.0)
		_draw_tex_fit(_tex_control_tower, air_center + Vector2(-150, -18), 58.0, tint)

		if nation.air_force_power >= 1:
			_draw_tex_fit(_tex_hangar_jet, air_center + Vector2(-60, -16), 62.0, tint)
			if not is_ruin:
				_draw_tex_fit(_tex_fighter_camo, air_center + Vector2(20, 6), 40.0, tint)
		if nation.air_force_power >= 4:
			_draw_tex_fit(_tex_hangar_heli, air_center + Vector2(85, -18), 58.0, tint)
			_draw_tex_fit(_tex_air_hq, air_center + Vector2(155, -16), 58.0, tint)
			if not is_ruin:
				_draw_tex_fit(_tex_heli_attack, air_center + Vector2(-10, -24), 38.0, tint)
		if nation.air_force_power >= 8:
			_draw_tex_fit(_tex_radar_truck, air_center + Vector2(-150, 24), 40.0, tint)
			_draw_tex_fit(_tex_sam_truck, air_center + Vector2(140, 24), 40.0, tint)
			_draw_tex_fit(_tex_aa_gun, air_center + Vector2(-95, 24), 36.0, tint)
			if not is_ruin:
				_draw_tex_fit(_tex_fighter_stealth, air_center + Vector2(70, 14), 42.0, tint)
				_draw_tex_fit(_tex_bomber_stealth, air_center + Vector2(10, 18), 44.0, tint)
		_canvas_area.draw_string(font, air_center + Vector2(-45, 48), "✈️ 공군 기지 (%d)" % nation.air_force_power, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color("#FFF3D1"))

	# 2. 해군 기지
	if nation.navy_power > 0:
		var naval_center := Vector2(320.0, 1110.0)
		_canvas_area.draw_rect(Rect2(naval_center + Vector2(-215, -62), Vector2(360, 32)), Color("#8E8A82"), true)
		_canvas_area.draw_rect(Rect2(naval_center + Vector2(-215, -62), Vector2(360, 32)), Color("#4D4944"), false, 2.0)
		_draw_tex_fit(_tex_pier_concrete, naval_center + Vector2(-120, -26), 62.0, tint)
		_draw_tex_fit(_tex_pier_concrete, naval_center + Vector2(10, -26), 62.0, tint)
		_draw_tex_fit(_tex_naval_hq, naval_center + Vector2(-165, -48), 52.0, tint)
		if not is_ruin:
			_draw_tex_fit(_tex_ship_patrol, naval_center + Vector2(-80, 28), 36.0, tint)
		if nation.navy_power >= 4:
			_draw_tex_fit(_tex_naval_radar, naval_center + Vector2(-40, -48), 44.0, tint)
			_draw_tex_fit(_tex_naval_turret, naval_center + Vector2(85, -48), 42.0, tint)
			if not is_ruin:
				_draw_tex_fit(_tex_submarine, naval_center + Vector2(10, 34), 34.0, tint)
				_draw_tex_fit(_tex_ship_frigate, naval_center + Vector2(110, 28), 40.0, tint)
		if nation.navy_power >= 8:
			if not is_ruin:
				_draw_tex_fit(_tex_ship_cruiser, naval_center + Vector2(-160, 58), 44.0, tint)
				_draw_tex_fit(_tex_ship_carrier, naval_center + Vector2(70, 70), 52.0, tint)
		_canvas_area.draw_string(font, naval_center + Vector2(-60, -70), "⚓ 해군 항만 기지 (%d)" % nation.navy_power, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color("#B8E6FF"))

	# 3. 육군 주둔지 (기갑 차량 최대 4대 + 보병 군인 분대 최대 6명 한계)
	if nation.army_power >= 12 and _extra_bank != null and not _extra_bank.military_vehicles.is_empty():
		var army_base := Vector2(745.0, 275.0)
		_canvas_area.draw_rect(Rect2(army_base + Vector2(-78, -32), Vector2(156, 64)), Color("#5C5748"), true)
		_canvas_area.draw_rect(Rect2(army_base + Vector2(-78, -32), Vector2(156, 64)), Color("#2F2D24"), false, 3.0)
		var unit_cnt := clampi((nation.army_power - 8) / 4, 1, 4)
		for u in range(unit_cnt):
			var u_tex := _extra_bank.wrecked_vehicles[u % _extra_bank.wrecked_vehicles.size()] if (is_ruin and not _extra_bank.wrecked_vehicles.is_empty()) else _extra_bank.military_vehicles[u % _extra_bank.military_vehicles.size()]
			var ux := -46.0 + float(u % 2) * 64.0
			var uy := -14.0 + float(u / 2) * 28.0
			_draw_tex_fit(u_tex, army_base + Vector2(ux, uy), 32.0, Color.WHITE)

		var squad_cnt := clampi((nation.army_power - 8) / 3, 2, 6)
		for s in range(squad_cnt):
			var s_tex: Texture2D = _tex_wounded_clean[s % _tex_wounded_clean.size()] if is_ruin else _tex_soldiers_clean[s % _tex_soldiers_clean.size()]
			var sx := 96.0 + float(s % 3) * 24.0
			var sy := -12.0 + float(s / 3) * 32.0
			_draw_tex_fit(s_tex, army_base + Vector2(sx, sy), 30.0, tint)

		_canvas_area.draw_string(font, army_base + Vector2(-45, 48), "🛡️ 육군 기지 (%d)" % nation.army_power, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color("#FFE0B2"))


func _draw_tex_fit(tex: Texture2D, pos: Vector2, target_h: float, tint: Color = Color.WHITE) -> void:
	if tex == null:
		return
	var t_sz := tex.get_size()
	var sc := target_h / maxf(1.0, t_sz.y)
	var draw_sz := Vector2(t_sz.x * sc, t_sz.y * sc)
	_canvas_area.draw_texture_rect(tex, Rect2(pos - draw_sz * 0.5, draw_sz), false, tint)


func _draw_city_vehicles(is_ruin: bool, is_war: bool) -> void:
	if _extra_bank == null or _extra_bank.civil_vehicles.is_empty():
		return
	for v: Dictionary in _static_vehicles:
		var pos: Vector2 = v["pos"]
		var idx := int(v["variant"])
		var tex: AtlasTexture = null
		if is_ruin and not _extra_bank.wrecked_vehicles.is_empty():
			tex = _extra_bank.wrecked_vehicles[idx % _extra_bank.wrecked_vehicles.size()]
		elif is_war and idx % 2 == 0 and not _extra_bank.military_vehicles.is_empty():
			tex = _extra_bank.military_vehicles[idx % _extra_bank.military_vehicles.size()]
		elif is_war and idx % 3 == 1 and not _extra_bank.rescue_vehicles.is_empty():
			tex = _extra_bank.rescue_vehicles[idx % _extra_bank.rescue_vehicles.size()]
		else:
			tex = _extra_bank.civil_vehicles[idx % _extra_bank.civil_vehicles.size()]

		if tex != null:
			var t_sz := tex.get_size()
			var sc := 34.0 / maxf(1.0, t_sz.y)
			var dw := t_sz.x * sc
			var dh := t_sz.y * sc
			var draw_w := -dw if bool(v["flip"]) else dw
			_canvas_area.draw_texture_rect(tex, Rect2(pos - Vector2(draw_w * 0.5, dh * 0.5), Vector2(draw_w, dh)), false)


func _draw_city_vfx(nation: NationData, is_ruin: bool) -> void:
	if _extra_bank == null:
		return

	if is_ruin and not _extra_bank.vfx_flames.is_empty():
		var city_cnt := mini(nation.get_target_city_count(), BUILDING_SLOTS.size())
		for i in range(city_cnt):
			if i % 2 == 0:
				var pos := BUILDING_SLOTS[i]
				var f_idx := int(floorf(_anim_time * 8.0 + float(i))) % _extra_bank.vfx_flames.size()
				var flame_tex := _extra_bank.vfx_flames[f_idx]
				var f_sz := flame_tex.get_size() * 0.28
				_canvas_area.draw_texture_rect(flame_tex, Rect2(pos - Vector2(f_sz.x * 0.5, f_sz.y * 0.8), f_sz), false)
				if not _extra_bank.vfx_smokes.is_empty():
					var s_tex := _extra_bank.vfx_smokes[i % mini(3, _extra_bank.vfx_smokes.size())]
					var s_sz := s_tex.get_size() * 0.30
					_canvas_area.draw_texture_rect(s_tex, Rect2(pos - Vector2(s_sz.x * 0.5, s_sz.y + 20.0), s_sz), false)

	if not _extra_bank.vfx_missiles.is_empty():
		for m: Dictionary in _active_missiles:
			var p := float(m["progress"])
			if p < 0.0 or p > 1.0:
				continue
			var pos := (m["from"] as Vector2).lerp(m["to"] as Vector2, p)
			var m_tex := _extra_bank.vfx_missiles[1 if _extra_bank.vfx_missiles.size() > 1 else 0]
			var m_sz := m_tex.get_size() * 0.38
			_canvas_area.draw_texture_rect(m_tex, Rect2(pos - m_sz * 0.5, m_sz), false)

	if not _extra_bank.vfx_explosions.is_empty():
		for ex: Dictionary in _active_explosions:
			var ratio := 1.0 - (float(ex["timer"]) / float(ex["max"]))
			var f_idx := clampi(int(ratio * float(_extra_bank.vfx_explosions.size())), 0, _extra_bank.vfx_explosions.size() - 1)
			var e_tex := _extra_bank.vfx_explosions[f_idx]
			var e_sz := e_tex.get_size() * 0.60
			_canvas_area.draw_texture_rect(e_tex, Rect2((ex["pos"] as Vector2) - e_sz * 0.5, e_sz), false)
