extends Node2D
## <잿빛 왕관 (The Ashen Crown)> 메인 씬 컨트롤러
## - 월드(ContinentView + CameraController + 하늘 색조 CanvasModulate)와
## - 전체 UI(상단 지표 HUD, 교사용 호스트 바, 우측 평화/전쟁 액션 도크, 하단 나무 판자 내레이션 바, 스킬트리, 테마별 전쟁/멸망 UI, 엔딩 영수증)를 통합합니다.

var sky_modulate: CanvasModulate
var continent_view: ContinentView
var camera_ctrl: CameraController
var sound_fx: SoundFX

## UI 참조
var hud_nation_label: Label
var hud_metrics_label: Label
var hud_timer_label: Label
var hud_alert_banner: Label

var teacher_pause_btn: Button
var speed_1x_btn: Button
var speed_2x_btn: Button
var speed_5x_btn: Button
var nation_count_spin: SpinBox
var regen_btn: Button
var lobby_btn: Button
var conclude_btn: Button
var teacher_panel: PanelContainer
var right_dock: PanelContainer
var dock_toggle_btn: Button
var _zoom_box: VBoxContainer
var _dock_collapsed: bool = false

var target_info_label: Label
var btn_resistance: Button
var btn_peace_project: Button
var btn_peace_aid: Button
var btn_peace_mediate: Button
var btn_peace_festival: Button
var btn_war_army: Button
var btn_war_navy: Button
var btn_war_air: Button
var btn_rec_army: Button
var btn_rec_navy: Button
var btn_rec_air: Button
var btn_pol_agitate: Button
var btn_occ_exploit: Button
var btn_occ_garrison: Button
var btn_occ_liberate: Button

var narration_bar: AdvisorNarrationBar
var skill_tree_modal: SkillTreeModal
var war_collapse_overlay: ThemeWarCollapseOverlay
var ending_receipt_modal: EndingReceiptModal
var lobby_modal: LobbyModal
var city_view: CityView
var view_toggle_btn: Button

var _project_cycle_idx: int = 0
var _first_war_siren_played: bool = false
const PROJECT_NAMES: Array[String] = ["평화의 다리", "국제 학교", "친환경 발전소"]


func _ready() -> void:
	_setup_world_nodes()
	_setup_ui_layer()
	_connect_game_manager_signals()

	# 기본 12개국(2~40명 학급 모둠 규모 조절 가능)으로 시뮬레이션 초기화 후 메인 로비 오픈
	GameManager.start_new_simulation(12, 20261124)
	_on_simulation_restarted()
	lobby_modal.open_modal(true)


func _setup_world_nodes() -> void:
	sky_modulate = CanvasModulate.new()
	sky_modulate.color = Color(1.0, 1.0, 1.0)
	add_child(sky_modulate)

	continent_view = ContinentView.new()
	continent_view.nation_clicked.connect(_on_continent_nation_clicked)
	add_child(continent_view)

	camera_ctrl = CameraController.new()
	camera_ctrl.lod_changed.connect(func(is_micro: bool, _z: float):
		continent_view.set_lod_mode(is_micro)
	)
	add_child(camera_ctrl)
	camera_ctrl.make_current()

	sound_fx = SoundFX.new()
	add_child(sound_fx)


func _setup_ui_layer() -> void:
	var canvas_layer := CanvasLayer.new()
	add_child(canvas_layer)

	var root_ui := Control.new()
	root_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_layer.add_child(root_ui)

	# -------------------------------------------------------------------------
	# 1. 상단 바: 핵심 국가 지표 HUD + 21년 실시간 타이머 + 교사용 호스트 제어
	# -------------------------------------------------------------------------
	var top_vbox := VBoxContainer.new()
	top_vbox.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_vbox.offset_left = 10
	top_vbox.offset_right = -10
	top_vbox.offset_top = 8
	top_vbox.add_theme_constant_override("separation", 6)
	root_ui.add_child(top_vbox)

	# 1-A. 핵심 지표 패널 (레트로 크림/갈색 테두리)
	var hud_panel := _create_retro_panel(Color("#F5E9D0"), Color("#6B4423"))
	top_vbox.add_child(hud_panel)

	var hud_hbox := HBoxContainer.new()
	hud_hbox.add_theme_constant_override("separation", 14)
	hud_panel.add_child(hud_hbox)

	hud_nation_label = Label.new()
	hud_nation_label.add_theme_color_override("font_color", Color("#2C1A0E"))
	hud_nation_label.add_theme_font_size_override("font_size", 14)
	hud_hbox.add_child(hud_nation_label)

	hud_metrics_label = Label.new()
	hud_metrics_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_metrics_label.clip_text = true
	hud_metrics_label.add_theme_color_override("font_color", Color("#1F3A28"))
	hud_metrics_label.add_theme_font_size_override("font_size", 13)
	hud_hbox.add_child(hud_metrics_label)

	hud_timer_label = Label.new()
	hud_timer_label.add_theme_color_override("font_color", Color("#8F1D1D"))
	hud_timer_label.add_theme_font_size_override("font_size", 13)
	hud_hbox.add_child(hud_timer_label)

	# 1-B. 교사용 호스트 제어 바 (일시정지, 배속 1x/2x/5x, 참여 인원 N=2~40명 설정, 즉시 결산)
	teacher_panel = _create_retro_panel(Color("#2D231B"), Color("#A8774C"))
	top_vbox.add_child(teacher_panel)

	var teacher_scroll := ScrollContainer.new()
	teacher_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	teacher_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	teacher_scroll.custom_minimum_size = Vector2(0, 34)
	teacher_panel.add_child(teacher_scroll)

	var teacher_hbox := HBoxContainer.new()
	teacher_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	teacher_hbox.add_theme_constant_override("separation", 8)
	teacher_scroll.add_child(teacher_hbox)

	var t_title := Label.new()
	t_title.text = "[교사용 제어]"
	t_title.add_theme_color_override("font_color", Color("#FFD166"))
	t_title.add_theme_font_size_override("font_size", 13)
	teacher_hbox.add_child(t_title)

	teacher_pause_btn = Button.new()
	teacher_pause_btn.text = "일시정지"
	_style_retro_button(teacher_pause_btn, Color("#4E3B2B"), Color("#A8774C"), Color("#F5E9D0"))
	teacher_pause_btn.pressed.connect(func(): GameManager.toggle_teacher_pause())
	teacher_hbox.add_child(teacher_pause_btn)

	speed_1x_btn = Button.new()
	speed_1x_btn.text = "1x"
	_style_retro_button(speed_1x_btn, Color("#4E3B2B"), Color("#A8774C"), Color("#F5E9D0"))
	speed_1x_btn.pressed.connect(func(): GameManager.set_time_scale(1.0))
	teacher_hbox.add_child(speed_1x_btn)

	speed_2x_btn = Button.new()
	speed_2x_btn.text = "2x"
	_style_retro_button(speed_2x_btn, Color("#4E3B2B"), Color("#A8774C"), Color("#F5E9D0"))
	speed_2x_btn.pressed.connect(func(): GameManager.set_time_scale(2.0))
	teacher_hbox.add_child(speed_2x_btn)

	speed_5x_btn = Button.new()
	speed_5x_btn.text = "5x"
	_style_retro_button(speed_5x_btn, Color("#4E3B2B"), Color("#A8774C"), Color("#F5E9D0"))
	speed_5x_btn.pressed.connect(func(): GameManager.set_time_scale(5.0))
	teacher_hbox.add_child(speed_5x_btn)

	var sep_t := VSeparator.new()
	teacher_hbox.add_child(sep_t)

	var count_lbl := Label.new()
	count_lbl.text = "국가 수(2~40):"
	count_lbl.add_theme_color_override("font_color", Color("#F5E9D0"))
	count_lbl.add_theme_font_size_override("font_size", 13)
	teacher_hbox.add_child(count_lbl)

	nation_count_spin = SpinBox.new()
	nation_count_spin.min_value = 2
	nation_count_spin.max_value = 40
	nation_count_spin.step = 1
	nation_count_spin.value = 12
	teacher_hbox.add_child(nation_count_spin)

	regen_btn = Button.new()
	regen_btn.text = "대륙 재생성"
	_style_retro_button(regen_btn, Color("#3E5C45"), Color("#82B38B"), Color("#F5E9D0"))
	regen_btn.pressed.connect(func():
		nation_count_spin.apply()
		var cnt := int(nation_count_spin.value)
		var new_seed := randi()
		if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
			NetworkManager.broadcast_start_simulation(cnt, new_seed, NetworkManager.host_ai_fill_empty)
		else:
			GameManager.start_new_simulation(cnt, new_seed, true)
			_on_simulation_restarted()
	)
	teacher_hbox.add_child(regen_btn)

	lobby_btn = Button.new()
	lobby_btn.text = "🌐 멀티플레이"
	_style_retro_button(lobby_btn, Color("#335470"), Color("#78A4C9"), Color("#F5E9D0"))
	lobby_btn.pressed.connect(func(): lobby_modal.open_modal(false))
	teacher_hbox.add_child(lobby_btn)

	var home_btn := Button.new()
	home_btn.text = "🏠 홈으로"
	_style_retro_button(home_btn, Color("#3E3228"), Color("#A8774C"), Color("#FFE8A3"))
	home_btn.pressed.connect(func():
		if not NetworkManager.is_multiplayer_active:
			GameManager.is_teacher_paused = true
		lobby_modal.open_modal(false)
	)
	teacher_hbox.add_child(home_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	teacher_hbox.add_child(spacer)

	conclude_btn = Button.new()
	conclude_btn.text = "21년 최종 결산"
	_style_retro_button(conclude_btn, Color("#7A2E2E"), Color("#D97A7A"), Color("#FFF3D1"))
	conclude_btn.pressed.connect(func(): GameManager.force_conclude_for_teacher())
	teacher_hbox.add_child(conclude_btn)

	# 글로벌 위기/반전 시위 경보 배너
	hud_alert_banner = Label.new()
	hud_alert_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_alert_banner.add_theme_color_override("font_color", Color("#FF5252"))
	hud_alert_banner.add_theme_font_size_override("font_size", 15)
	_first_war_siren_played = false
	hud_alert_banner.visible = false
	top_vbox.add_child(hud_alert_banner)

	# -------------------------------------------------------------------------
	# 2. 우측 도크: 카메라/스킬트리 & 적극적 평화 액션 4종 & 역설적 전쟁 액션
	# -------------------------------------------------------------------------
	right_dock = _create_retro_panel(Color("#F5E9D0"), Color("#6B4423"))
	right_dock.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_dock.offset_left = -345
	right_dock.offset_right = -10
	right_dock.offset_top = 115
	right_dock.offset_bottom = 770
	root_ui.add_child(right_dock)

	var dock_scroll := ScrollContainer.new()
	dock_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dock_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	dock_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_dock.add_child(dock_scroll)

	var dock_vbox := VBoxContainer.new()
	dock_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_vbox.add_theme_constant_override("separation", 7)
	dock_scroll.add_child(dock_vbox)

	# 모바일/좁은 화면용 우측 도크 접기/펼치기 버튼 & 맵 줌(+/-) 버튼
	dock_toggle_btn = Button.new()
	dock_toggle_btn.text = "▶ 메뉴 접기"
	dock_toggle_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	dock_toggle_btn.offset_left = -124
	dock_toggle_btn.offset_right = -10
	dock_toggle_btn.offset_top = 82
	dock_toggle_btn.offset_bottom = 112
	_style_retro_button(dock_toggle_btn, Color("#3B281B"), Color("#A8774C"), Color("#FFF3D1"))
	dock_toggle_btn.pressed.connect(func():
		_dock_collapsed = not _dock_collapsed
		_update_responsive_hud()
	)
	root_ui.add_child(dock_toggle_btn)

	_zoom_box = VBoxContainer.new()
	_zoom_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_zoom_box.offset_left = 14
	_zoom_box.offset_right = 56
	_zoom_box.offset_top = -204
	_zoom_box.offset_bottom = -114
	_zoom_box.add_theme_constant_override("separation", 6)
	root_ui.add_child(_zoom_box)

	var map_zoom_in := Button.new()
	map_zoom_in.text = "＋"
	map_zoom_in.custom_minimum_size = Vector2(40, 40)
	_style_retro_button(map_zoom_in, Color("#2D231B"), Color("#A8774C"), Color("#FFF3D1"))
	map_zoom_in.pressed.connect(func(): camera_ctrl.zoom_in_step())
	_zoom_box.add_child(map_zoom_in)

	var map_zoom_out := Button.new()
	map_zoom_out.text = "－"
	map_zoom_out.custom_minimum_size = Vector2(40, 40)
	_style_retro_button(map_zoom_out, Color("#2D231B"), Color("#A8774C"), Color("#FFF3D1"))
	map_zoom_out.pressed.connect(func(): camera_ctrl.zoom_out_step())
	_zoom_box.add_child(map_zoom_out)

	# 카메라 & 도시 화면 전환 & 스킬트리 버튼
	var nav_hbox := HBoxContainer.new()
	nav_hbox.add_theme_constant_override("separation", 6)
	dock_vbox.add_child(nav_hbox)

	view_toggle_btn = Button.new()
	view_toggle_btn.text = "🏙️ 내 도시 화면"
	view_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(view_toggle_btn, Color("#3B7A57"), Color("#1E4D33"), Color("#FFFFFF"))
	view_toggle_btn.pressed.connect(func(): _toggle_city_screen(GameManager.local_player_nation_id))
	nav_hbox.add_child(view_toggle_btn)

	var focus_home_btn := Button.new()
	focus_home_btn.text = "내 영토"
	_style_retro_button(focus_home_btn, Color("#DFC89D"), Color("#7A5230"), Color("#2C1A0E"))
	focus_home_btn.pressed.connect(func():
		if city_view.visible:
			_close_city_screen()
		_focus_on_local_nation()
	)
	nav_hbox.add_child(focus_home_btn)

	var open_skill_btn := Button.new()
	open_skill_btn.text = "스킬트리"
	_style_retro_button(open_skill_btn, Color("#DFC89D"), Color("#7A5230"), Color("#2C1A0E"))
	open_skill_btn.pressed.connect(func(): skill_tree_modal.open_modal())
	nav_hbox.add_child(open_skill_btn)

	dock_vbox.add_child(HSeparator.new())

	# 선택된 대상 국가 정보 & 플레이 국가 전환 / 대상국 도시 구경 버튼
	target_info_label = Label.new()
	target_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	target_info_label.add_theme_color_override("font_color", Color("#2C1A0E"))
	target_info_label.add_theme_font_size_override("font_size", 13)
	dock_vbox.add_child(target_info_label)

	var inspect_city_btn := Button.new()
	inspect_city_btn.text = "🏙️ 대상국 도시 구경하기"
	inspect_city_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(inspect_city_btn, Color("#4E6E8E"), Color("#243E57"), Color("#FFFFFF"))
	inspect_city_btn.pressed.connect(func():
		var tid := continent_view.selected_target_nation_id
		if tid >= 0:
			city_view.open_for_nation(tid)
			narration_bar.visible = false
			view_toggle_btn.text = "🗺️ 대륙 맵으로"
	)
	dock_vbox.add_child(inspect_city_btn)

	btn_resistance = Button.new()
	btn_resistance.text = "✊ 지하 저항군 결집 (0%)"
	btn_resistance.tooltip_text = "멸망/피점령 상태에서 10초마다 저항군을 결집해 점령국을 압박하고 100% 달성 시 독립 부활합니다."
	btn_resistance.visible = false
	_style_retro_button(btn_resistance, Color("#FDE68A"), Color("#B45309"), Color("#451A03"))
	btn_resistance.pressed.connect(_on_pressed_resistance)
	dock_vbox.add_child(btn_resistance)

	dock_vbox.add_child(HSeparator.new())

	# 적극적 평화 루트 실시간 액션 4종
	var peace_header := Label.new()
	peace_header.text = "[외교 · 평화 행동]"
	peace_header.add_theme_color_override("font_color", Color("#1E7E34"))
	peace_header.add_theme_font_size_override("font_size", 13)
	dock_vbox.add_child(peace_header)

	btn_peace_project = Button.new()
	btn_peace_project.text = "공동 프로젝트 (80G)"
	btn_peace_project.tooltip_text = "이웃국과 국경에 평화의 다리·국제 학교·친환경 발전소를 세워 양국 자원과 행복도를 높입니다."
	_style_retro_button(btn_peace_project, Color("#DCEBD8"), Color("#3E7B4E"), Color("#173B21"))
	btn_peace_project.pressed.connect(_on_pressed_peace_project)
	dock_vbox.add_child(btn_peace_project)

	btn_peace_aid = Button.new()
	btn_peace_aid.text = "인도적 구호·복구 (70G)"
	btn_peace_aid.tooltip_text = "전쟁으로 검게 탄 이웃국의 폐허를 초록 땅으로 복구합니다."
	_style_retro_button(btn_peace_aid, Color("#DCEBD8"), Color("#3E7B4E"), Color("#173B21"))
	btn_peace_aid.pressed.connect(_on_pressed_peace_aid)
	dock_vbox.add_child(btn_peace_aid)

	btn_peace_mediate = Button.new()
	btn_peace_mediate.text = "평화 중재 · 30초 휴전 (60G)"
	btn_peace_mediate.tooltip_text = "교전 중인 두 나라 사이에 개입하여 30초간 강제 휴전을 발동합니다."
	_style_retro_button(btn_peace_mediate, Color("#DCEBD8"), Color("#3E7B4E"), Color("#173B21"))
	btn_peace_mediate.pressed.connect(_on_pressed_peace_mediate)
	dock_vbox.add_child(btn_peace_mediate)

	btn_peace_festival = Button.new()
	btn_peace_festival.text = "문화 축제 개최 (50G)"
	btn_peace_festival.tooltip_text = "국경 너머 픽셀 불꽃놀이로 정치적 선동과 불신을 정화합니다."
	_style_retro_button(btn_peace_festival, Color("#DCEBD8"), Color("#3E7B4E"), Color("#173B21"))
	btn_peace_festival.pressed.connect(_on_pressed_peace_festival)
	dock_vbox.add_child(btn_peace_festival)

	dock_vbox.add_child(HSeparator.new())

	# 역설적 전쟁 & 점령 & 배상금 & 해군 액션
	var war_header := Label.new()
	war_header.text = "[군사 · 점령 · 선동]"
	war_header.add_theme_color_override("font_color", Color("#A93226"))
	war_header.add_theme_font_size_override("font_size", 13)
	dock_vbox.add_child(war_header)

	# 병력 증강 행 (+육군 / +해군함대 / +공군)
	var recruit_hbox := HBoxContainer.new()
	recruit_hbox.add_theme_constant_override("separation", 4)
	dock_vbox.add_child(recruit_hbox)

	btn_rec_army = Button.new()
	btn_rec_army.text = "+육군(50G)"
	btn_rec_army.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_rec_army, Color("#EAD3CD"), Color("#8F3B33"), Color("#421410"))
	btn_rec_army.pressed.connect(func(): _execute_recruit_action("army"))
	recruit_hbox.add_child(btn_rec_army)

	btn_rec_navy = Button.new()
	btn_rec_navy.text = "+해군(65G)"
	btn_rec_navy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_rec_navy, Color("#EAD3CD"), Color("#8F3B33"), Color("#421410"))
	btn_rec_navy.pressed.connect(func(): _execute_recruit_action("navy"))
	recruit_hbox.add_child(btn_rec_navy)

	btn_rec_air = Button.new()
	btn_rec_air.text = "+공군(95G)"
	btn_rec_air.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_rec_air, Color("#EAD3CD"), Color("#8F3B33"), Color("#421410"))
	btn_rec_air.pressed.connect(func(): _execute_recruit_action("air_force"))
	recruit_hbox.add_child(btn_rec_air)

	btn_war_army = Button.new()
	btn_war_army.text = "육군 진격 · 점령 (60G)"
	btn_war_army.tooltip_text = "인접국 영토를 점령하고 배상금을 약탈합니다. (국경 초토화 위험)"
	_style_retro_button(btn_war_army, Color("#EEDAD5"), Color("#993D33"), Color("#421410"))
	btn_war_army.pressed.connect(func(): _execute_military_action("army"))
	dock_vbox.add_child(btn_war_army)

	btn_war_navy = Button.new()
	btn_war_navy.text = "해군 봉쇄 · 상륙 (85G+)"
	btn_war_navy.tooltip_text = "25초간 적 항구를 봉쇄(무역·구호 차단)하고 해안 영토를 상륙 점령합니다."
	_style_retro_button(btn_war_navy, Color("#EEDAD5"), Color("#993D33"), Color("#421410"))
	btn_war_navy.pressed.connect(func(): _execute_military_action("navy"))
	dock_vbox.add_child(btn_war_navy)

	btn_war_air = Button.new()
	btn_war_air.text = "공군 초토화 폭격 (120G)"
	btn_war_air.tooltip_text = "적 영토를 즉시 완전 폐허(생산량 0)로 만듭니다. (입체 작전 필요)"
	_style_retro_button(btn_war_air, Color("#EEDAD5"), Color("#993D33"), Color("#421410"))
	btn_war_air.pressed.connect(func(): _execute_military_action("air_force"))
	dock_vbox.add_child(btn_war_air)

	btn_pol_agitate = Button.new()
	btn_pol_agitate.text = "정치적 선동 (언론 장악)"
	btn_pol_agitate.tooltip_text = "지지율 임시 +20%, 대신 3년간 평화 외교가 잠깁니다."
	_style_retro_button(btn_pol_agitate, Color("#E4D8EC"), Color("#6E458A"), Color("#2E1840"))
	btn_pol_agitate.pressed.connect(_on_pressed_political_agitation)
	dock_vbox.add_child(btn_pol_agitate)

	# 점령지 3대 통치 정책 행 (강제 수탈 / 군사 기지화 / 평화 자치 반환)
	var occ_hbox := HBoxContainer.new()
	occ_hbox.add_theme_constant_override("separation", 4)
	dock_vbox.add_child(occ_hbox)

	btn_occ_exploit = Button.new()
	btn_occ_exploit.text = "💰점령수탈"
	btn_occ_exploit.tooltip_text = "전쟁으로 점령한 상대 도시 구역이 있을 때만 활성화됩니다."
	btn_occ_exploit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_occ_exploit, Color("#F2D2CE"), Color("#A3362B"), Color("#421410"))
	btn_occ_exploit.pressed.connect(func(): _execute_occupation_policy(continent_view.selected_target_nation_id, "exploit"))
	occ_hbox.add_child(btn_occ_exploit)

	btn_occ_garrison = Button.new()
	btn_occ_garrison.text = "🪖기지화(55G)"
	btn_occ_garrison.tooltip_text = "전쟁으로 점령한 상대 도시 구역이 있을 때만 활성화됩니다."
	btn_occ_garrison.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_occ_garrison, Color("#EFE0C4"), Color("#996515"), Color("#3D2506"))
	btn_occ_garrison.pressed.connect(func(): _execute_occupation_policy(continent_view.selected_target_nation_id, "garrison"))
	occ_hbox.add_child(btn_occ_garrison)

	btn_occ_liberate = Button.new()
	btn_occ_liberate.text = "🕊️자치반환"
	btn_occ_liberate.tooltip_text = "전쟁으로 점령한 상대 도시 구역이 있을 때만 활성화됩니다."
	btn_occ_liberate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_retro_button(btn_occ_liberate, Color("#D6EAD8"), Color("#2E7D32"), Color("#113814"))
	btn_occ_liberate.pressed.connect(func(): _execute_occupation_policy(continent_view.selected_target_nation_id, "liberate"))
	occ_hbox.add_child(btn_occ_liberate)

	# -------------------------------------------------------------------------
	# 3. 하단 나무 판자 내레이션 바 (좌측 조언자 픽셀 초상화 + 우측 타자기 효과)
	# -------------------------------------------------------------------------
	narration_bar = AdvisorNarrationBar.new()
	narration_bar.sound_fx = sound_fx
	narration_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	narration_bar.offset_left = 10
	narration_bar.offset_right = -10
	narration_bar.offset_top = -102
	narration_bar.offset_bottom = -8
	root_ui.add_child(narration_bar)

	# -------------------------------------------------------------------------
	# 3-A. 독립 풀 스크린 [내 도시 페이지] (narration_bar보다 나중에 추가해 하단 클릭 차단 방지)
	# -------------------------------------------------------------------------
	city_view = CityView.new()
	city_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	city_view.back_to_map_requested.connect(func():
		view_toggle_btn.text = "🏙️ 내 도시 화면"
		narration_bar.visible = true
	)
	city_view.open_skill_tree_requested.connect(func(): skill_tree_modal.open_modal())
	city_view.recruit_military_requested.connect(func(utype: String): _execute_recruit_action(utype))
	city_view.occupation_policy_requested.connect(func(tid: int, ptype: String): _execute_occupation_policy(tid, ptype))
	root_ui.add_child(city_view)

	# -------------------------------------------------------------------------
	# 4. 팝업 모달들 (스킬트리 / 테마별 전쟁·멸망 오버레이 / 21년 영수증 엔딩 / 멀티 로비)
	# -------------------------------------------------------------------------
	skill_tree_modal = SkillTreeModal.new()
	skill_tree_modal.sound_fx = sound_fx
	root_ui.add_child(skill_tree_modal)

	war_collapse_overlay = ThemeWarCollapseOverlay.new()
	war_collapse_overlay.sound_fx = sound_fx
	root_ui.add_child(war_collapse_overlay)

	ending_receipt_modal = EndingReceiptModal.new()
	ending_receipt_modal.sound_fx = sound_fx
	ending_receipt_modal.restart_requested.connect(func(cnt: int):
		if NetworkManager.is_multiplayer_active:
			if NetworkManager.is_host:
				NetworkManager.broadcast_start_simulation(cnt, randi(), NetworkManager.host_ai_fill_empty)
		else:
			GameManager.start_new_simulation(cnt, randi(), true)
			_on_simulation_restarted()
	)
	root_ui.add_child(ending_receipt_modal)

	lobby_modal = LobbyModal.new()
	lobby_modal.start_offline_requested.connect(func(cnt: int, archetype_idx: int):
		nation_count_spin.value = cnt
		GameManager.start_new_simulation(cnt, randi(), true)
		if archetype_idx >= 0:
			var found_match := false
			for nid: int in GameManager.nations.keys():
				var n: NationData = GameManager.nations[nid]
				if n.archetype == archetype_idx:
					GameManager.local_player_nation_id = nid
					found_match = true
					break
			if not found_match and GameManager.nations.has(0):
				var n0: NationData = GameManager.nations[0]
				n0.archetype = archetype_idx
				n0.theme_profile = ThemeProfile.create_preset(archetype_idx)
		_on_simulation_restarted()
	)
	root_ui.add_child(lobby_modal)
	lobby_modal.visibility_changed.connect(_sync_intro_early_bgm)

	var game_ver_lbl := Label.new()
	game_ver_lbl.text = GameManager.APP_VERSION
	game_ver_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_ver_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	game_ver_lbl.offset_left = -90
	game_ver_lbl.offset_right = -10
	game_ver_lbl.offset_top = -22
	game_ver_lbl.offset_bottom = -4
	game_ver_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	game_ver_lbl.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 0.65))
	game_ver_lbl.add_theme_font_size_override("font_size", 11)
	root_ui.add_child(game_ver_lbl)

	get_viewport().size_changed.connect(_update_responsive_hud)
	_update_responsive_hud()


func _create_retro_panel(bg_col: Color, border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg_col
	style.border_color = border_col
	style.set_border_width_all(3)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _style_retro_button(btn: Button, bg_col: Color, border_col: Color, text_col: Color) -> void:
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_font_size_override("font_size", 13)

	var make_box := func(bg: Color, border: Color) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		return sb

	btn.add_theme_stylebox_override("normal", make_box.call(bg_col, border_col))
	btn.add_theme_stylebox_override("hover", make_box.call(bg_col.lightened(0.08), border_col.lightened(0.1)))
	btn.add_theme_stylebox_override("pressed", make_box.call(bg_col.darkened(0.12), border_col))
	btn.add_theme_stylebox_override("disabled", make_box.call(bg_col.darkened(0.25), border_col.darkened(0.3)))


func _connect_game_manager_signals() -> void:
	GameManager.year_changed.connect(func(_yr: int, _era: int, _title: String):
		_sync_intro_early_bgm()
		_refresh_hud()
		if skill_tree_modal.visible:
			skill_tree_modal.refresh_tree_state()
	)
	GameManager.resource_tick_processed.connect(func(_tick: int):
		continent_view.refresh_territory_pixels()
		_refresh_hud()
	)
	GameManager.time_updated.connect(_on_time_updated)
	GameManager.teacher_control_changed.connect(func(paused: bool, _spd: float):
		teacher_pause_btn.text = "수업 재개" if paused else "일시정지"
		_refresh_hud()
	)
	GameManager.narration_requested.connect(func(speaker: String, msg: String, arch: int):
		narration_bar.show_narration(speaker, msg, arch)
	)
	GameManager.skill_unlocked.connect(func(nid: int, sid: String):
		continent_view.refresh_territory_pixels()
		_refresh_hud()
		if nid == GameManager.local_player_nation_id and GameManager.skill_catalog.has(sid):
			var node: SkillNodeData = GameManager.skill_catalog[sid]
			narration_bar.show_narration("정책 해금 완료", "[%s] 정책이 발효되었습니다: %s" % [node.title, node.summary], GameManager.get_local_nation().archetype)
	)
	GameManager.war_declared.connect(func(att_id: int, def_id: int, _arch: int):
		if GameManager.nations.has(att_id) and GameManager.nations.has(def_id):
			var att: NationData = GameManager.nations[att_id]
			var def: NationData = GameManager.nations[def_id]
			# 내 국가가 공격하거나 공격받았을 때 테마별 차별화 전쟁 경고 UI 출력
			if att_id == GameManager.local_player_nation_id or def_id == GameManager.local_player_nation_id:
				var target_for_ui := def if def_id == GameManager.local_player_nation_id else att
				war_collapse_overlay.show_war_warning(att.nation_name, target_for_ui)
	)
	GameManager.battle_occurred.connect(func(payload: Dictionary):
		var att_id: int = payload.get("attacker_id", 0)
		var def_id: int = payload.get("defender_id", 0)
		var unit_type: String = payload.get("unit_type", "army")
		var outcome: String = str(payload.get("outcome", "stalemate"))
		continent_view.spawn_military_transit(att_id, def_id, unit_type)
		if outcome == "repelled":
			# 역공 반격 애니메이션: 방어국 -> 공격국으로 반격 부대 출격!
			continent_view.spawn_military_transit(def_id, att_id, unit_type)
		continent_view.refresh_territory_pixels()
		if city_view.visible and (city_view.inspected_nation_id == def_id or city_view.inspected_nation_id == att_id):
			city_view.trigger_bombardment_vfx()
			city_view.refresh_live_view()
		if sound_fx:
			if not _first_war_siren_played:
				_first_war_siren_played = true
				sound_fx.play_air_raid_siren()
			if att_id == GameManager.local_player_nation_id or def_id == GameManager.local_player_nation_id:
				sound_fx.play_war_cannon()
		camera_ctrl.trigger_camera_shake(11.0 if outcome == "repelled" else (9.0 if unit_type == "air_force" else 5.0))
		narration_bar.show_narration("전선 긴급 보고", str(payload.get("message", "")), GameManager.get_local_nation().archetype)
		_refresh_world_atmosphere()
		_refresh_hud()
	)
	GameManager.peace_action_executed.connect(func(payload: Dictionary):
		continent_view.spawn_peace_visual(payload)
		if sound_fx:
			sound_fx.play_peace_chime()
		narration_bar.show_narration("평화·외교 소식", str(payload.get("message", "")), GameManager.get_local_nation().archetype)
		if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
			NetworkManager.broadcast_world_event("peace", payload)
		_refresh_world_atmosphere()
		_refresh_hud()
	)
	GameManager.nation_collapsed.connect(func(nid: int, _arch: int, reason: String):
		continent_view.refresh_territory_pixels()
		if GameManager.nations.has(nid):
			var n: NationData = GameManager.nations[nid]
			war_collapse_overlay.show_collapse_screen(n, reason)
		_refresh_hud()
	)
	GameManager.global_crisis_triggered.connect(func(_ctype: String, desc: String):
		hud_alert_banner.text = "⚠️ " + desc
		hud_alert_banner.visible = true
		if sound_fx:
			sound_fx.play_air_raid_siren()
		narration_bar.show_narration("대륙 비상 경보", desc, ThemeProfile.Archetype.INDUSTRY_WAR)
		_refresh_world_atmosphere()
	)
	GameManager.game_ended.connect(func(receipt: Dictionary):
		ending_receipt_modal.present_ending_receipt(receipt)
	)

	# 멀티플레이어 호스트/클라이언트 실시간 동기화 시그널 연결 (MQTT 방 코드 중계)
	NetworkManager.simulation_started_from_host.connect(func(cnt: int, mseed: int, assignments: Dictionary):
		ending_receipt_modal.visible = false
		ending_receipt_modal.grayscale_overlay.visible = false
		nation_count_spin.value = cnt
		var ai_enabled := NetworkManager.host_ai_fill_empty if NetworkManager.is_host else false
		GameManager.start_new_simulation(cnt, mseed, ai_enabled)
		GameManager.local_player_nation_id = NetworkManager.get_human_assigned_nation_id(assignments)
		_on_simulation_restarted()
		_refresh_multiplayer_ui()
		if NetworkManager.is_host:
			NetworkManager.broadcast_world_snapshot(GameManager.build_world_snapshot())
	)
	NetworkManager.state_snapshot_received.connect(func(snap: Dictionary):
		GameManager.apply_world_snapshot(snap)
		continent_view.refresh_territory_pixels()
		_refresh_world_atmosphere()
		_refresh_hud()
		if skill_tree_modal.visible:
			skill_tree_modal.refresh_tree_state()
		if city_view.visible:
			city_view.refresh_live_view()
	)
	NetworkManager.lobby_updated.connect(func(_players: Dictionary):
		_refresh_multiplayer_ui()
	)
	NetworkManager.connection_status_changed.connect(func(_text: String, _is_conn: bool):
		_refresh_multiplayer_ui()
	)
	NetworkManager.action_feedback_received.connect(func(ok: bool, msg: String):
		if msg != "":
			narration_bar.show_narration(
				"교사 호스트 응답",
				("✅ " if ok else "⚠️ ") + msg,
				GameManager.get_local_nation().archetype
			)
	)
	NetworkManager.world_event_received.connect(func(ev_type: String, payload: Dictionary):
		if ev_type == "battle":
			var att_id: int = int(payload.get("attacker_id", 0))
			var def_id: int = int(payload.get("defender_id", 0))
			var unit_type: String = str(payload.get("unit_type", "army"))
			var outcome: String = str(payload.get("outcome", "stalemate"))
			continent_view.spawn_military_transit(att_id, def_id, unit_type)
			if outcome == "repelled":
				continent_view.spawn_military_transit(def_id, att_id, unit_type)
			continent_view.refresh_territory_pixels()
			if city_view.visible and (city_view.inspected_nation_id == def_id or city_view.inspected_nation_id == att_id):
				city_view.trigger_bombardment_vfx()
			if sound_fx and (att_id == GameManager.local_player_nation_id or def_id == GameManager.local_player_nation_id):
				sound_fx.play_war_cannon()
			camera_ctrl.trigger_camera_shake(11.0 if outcome == "repelled" else (9.0 if unit_type == "air_force" else 5.0))
			narration_bar.show_narration("전선 긴급 보고", str(payload.get("message", "")), GameManager.get_local_nation().archetype)
		elif ev_type == "peace":
			continent_view.spawn_peace_visual(payload)
			if sound_fx:
				sound_fx.play_peace_chime()
			narration_bar.show_narration("평화·외교 소식", str(payload.get("message", "")), GameManager.get_local_nation().archetype)
		elif ev_type == "war_declared":
			var att_id: int = int(payload.get("attacker_id", -1))
			var def_id: int = int(payload.get("defender_id", -1))
			if GameManager.nations.has(att_id) and GameManager.nations.has(def_id):
				if att_id == GameManager.local_player_nation_id or def_id == GameManager.local_player_nation_id:
					var att: NationData = GameManager.nations[att_id]
					var def: NationData = GameManager.nations[def_id]
					var target_for_ui := def if def_id == GameManager.local_player_nation_id else att
					war_collapse_overlay.show_war_warning(att.nation_name, target_for_ui)
		elif ev_type == "nation_collapsed":
			var nid: int = int(payload.get("nation_id", -1))
			var reason: String = str(payload.get("reason", ""))
			continent_view.refresh_territory_pixels()
			if GameManager.nations.has(nid):
				war_collapse_overlay.show_collapse_screen(GameManager.nations[nid], reason)
			_refresh_hud()
	)
	NetworkManager.game_ended_from_host.connect(func(receipt: Dictionary):
		GameManager.is_match_running = false
		ending_receipt_modal.present_ending_receipt(receipt)
	)


func _refresh_multiplayer_ui() -> void:
	var is_client := NetworkManager.is_multiplayer_active and not NetworkManager.is_host
	if teacher_panel:
		teacher_panel.visible = not is_client
	if teacher_pause_btn:
		teacher_pause_btn.disabled = is_client
	if speed_1x_btn:
		speed_1x_btn.disabled = is_client
	if speed_2x_btn:
		speed_2x_btn.disabled = is_client
	if speed_5x_btn:
		speed_5x_btn.disabled = is_client
	if nation_count_spin:
		nation_count_spin.editable = not is_client
	if regen_btn:
		regen_btn.disabled = is_client
	if conclude_btn:
		conclude_btn.disabled = is_client
	if lobby_btn:
		if NetworkManager.is_multiplayer_active and NetworkManager.room_code != "":
			var role_icon := "🎓" if NetworkManager.is_host else "🧑‍🎓"
			var sync_icon := "🟢" if NetworkManager.ws_connected else "🔴재연결"
			lobby_btn.text = "%s%s 방 %s (%d명)" % [
				sync_icon,
				role_icon,
				NetworkManager.room_code,
				NetworkManager.connected_players.size()
			]
		else:
			lobby_btn.text = "🌐 멀티플레이"
	_update_responsive_hud()


func _update_responsive_hud() -> void:
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var is_portrait := vp.y > vp.x or vp.x < 960.0
	var is_client := NetworkManager.is_multiplayer_active and not NetworkManager.is_host
	var top_bar_bottom := 54.0 if is_client else 104.0

	if dock_toggle_btn:
		dock_toggle_btn.offset_top = top_bar_bottom + 4.0
		dock_toggle_btn.offset_bottom = top_bar_bottom + 34.0
		dock_toggle_btn.text = "☰ 액션 메뉴" if _dock_collapsed else "▶ 메뉴 접기"
		dock_toggle_btn.visible = (city_view == null or not city_view.visible)

	if right_dock:
		right_dock.visible = not _dock_collapsed
		var dock_w := minf(335.0, vp.x - 20.0) if is_portrait else 335.0
		right_dock.offset_left = -dock_w - 10.0
		right_dock.offset_right = -10.0
		right_dock.offset_top = top_bar_bottom + 38.0
		right_dock.offset_bottom = maxf(top_bar_bottom + 240.0, vp.y - 118.0)

	if _zoom_box:
		_zoom_box.visible = (city_view == null or not city_view.visible)


func _sync_intro_early_bgm() -> void:
	if not sound_fx:
		return
	if (lobby_modal != null and lobby_modal.visible) or (GameManager.is_match_running and GameManager.current_year <= 7):
		sound_fx.play_bgm(SoundFX.INTRO_BGM_PATH)
	elif GameManager.is_match_running and GameManager.current_year <= 14:
		sound_fx.play_bgm(SoundFX.MID_BGM_PATH)
	elif GameManager.is_match_running:
		sound_fx.play_bgm(SoundFX.LATE_BGM_PATH)
	else:
		sound_fx.stop_intro_bgm(1.2)


func _on_simulation_restarted() -> void:
	_first_war_siren_played = false
	_sync_intro_early_bgm()
	hud_alert_banner.visible = false
	continent_view.rebuild_from_game_manager()
	var local_n := GameManager.get_local_nation()
	if not local_n.neighbor_ids.is_empty():
		continent_view.selected_target_nation_id = local_n.neighbor_ids[0]
	else:
		continent_view.selected_target_nation_id = 1 if GameManager.nations.has(1) else 0
	continent_view.refresh_territory_pixels()
	# 맵 전환 시 카메라를 새 대륙의 내 영토 위치로 즉시 스냅 이동
	camera_ctrl.snap_to_world_point(local_n.capital_position, 1.15)
	_refresh_world_atmosphere()
	_refresh_hud()
	if skill_tree_modal.visible:
		skill_tree_modal.refresh_tree_state()


func _focus_on_local_nation() -> void:
	var local_n := GameManager.get_local_nation()
	camera_ctrl.focus_on_world_point(local_n.capital_position, 1.15)


func _toggle_city_screen(nation_id: int) -> void:
	if city_view.visible:
		_close_city_screen()
	else:
		city_view.open_for_nation(nation_id)
		narration_bar.visible = false
		view_toggle_btn.text = "🗺️ 대륙 맵으로"
		_update_responsive_hud()


func _close_city_screen() -> void:
	city_view.close_city_view()
	narration_bar.visible = true
	view_toggle_btn.text = "🏙️ 내 도시 화면"
	_update_responsive_hud()
	view_toggle_btn.text = "🏙️ 내 도시 화면"


func _on_continent_nation_clicked(nation_id: int) -> void:
	_refresh_hud()
	if GameManager.nations.has(nation_id):
		var n: NationData = GameManager.nations[nation_id]
		var rel := "인접국(육로 연결)" if GameManager.get_local_nation().neighbor_ids.has(nation_id) else "원거리 국가(해로/공로)"
		if nation_id == GameManager.local_player_nation_id:
			rel = "내 국가"
		var total_mil := n.army_power + n.navy_power + n.air_force_power
		narration_bar.show_narration(
			"%s 정보 (%s)" % [n.nation_name, n.theme_profile.theme_name],
			"[%s] 👥인구: %d | 💰예산: %dG | 😊행복: %d%% | 🛡️군사력: %d (육%d/해%d/공%d) | 상태: %s" % [
				rel,
				n.population,
				n.gold,
				int(round(n.get_displayed_happiness())),
				total_mil,
				n.army_power,
				n.navy_power,
				n.air_force_power,
				"잿빛 폐허(구호 필요!)" if n.is_devastated_ruin else ("교전 중" if n.is_at_war() else "평화")
			],
			n.archetype
		)


var _last_hud_sec: int = -1

func _on_time_updated(yr: int, yr_prog: float, total_rem: float) -> void:
	var mins := int(total_rem) / 60
	var secs := int(total_rem) % 60
	var pause_tag := " [일시정지]" if GameManager.is_teacher_paused else ""
	var era_short := "번영기" if GameManager.current_era == 1 else ("갈등기" if GameManager.current_era == 2 else "결전기")
	hud_timer_label.text = "%d/%d년(%d%%) %s | %02d:%02d (%.0fx)%s" % [
		yr,
		GameManager.MAX_YEARS,
		int(yr_prog * 100.0),
		era_short,
		mins,
		secs,
		GameManager.speed_multiplier,
		pause_tag
	]
	if secs != _last_hud_sec:
		_last_hud_sec = secs
		var local_n := GameManager.get_local_nation()
		if local_n.attack_cooldown_timer > 0.0 or local_n.forced_truce_timer > 0.0 or local_n.naval_blockade_timer > 0.0 or local_n.agitation_cooldown_timer > 0.0 or local_n.resistance_cooldown_timer > 0.0 or not local_n.exploit_cooldowns.is_empty():
			_refresh_hud()


func _refresh_hud() -> void:
	var local_n := GameManager.get_local_nation()
	var theme_title := local_n.theme_profile.theme_name if local_n.theme_profile else "기본"
	hud_nation_label.text = "[%s] (%s)" % [local_n.nation_name, theme_title]

	var disp_hap := local_n.get_displayed_happiness()
	var protest_tag := " [반전시위]" if local_n.is_anti_war_protesting else ""
	var ruin_tag := " [폐허:생산0]" if local_n.is_devastated_ruin else ""
	var truce_tag := (" [휴전%ds]" % int(ceil(local_n.forced_truce_timer))) if local_n.forced_truce_timer > 0.0 else ""
	var blockade_tag := (" [봉쇄%ds]" % int(ceil(local_n.naval_blockade_timer))) if local_n.naval_blockade_timer > 0.0 else ""
	var rep_tag := ("(+%d)" % local_n.war_reparations_income) if local_n.war_reparations_income > 0 else ""

	hud_metrics_label.text = "인구 %d | 금 %d%s | 행복 %d%%%s | 군사 %d/%d/%d | 점령 +%d | PP %d%s%s%s" % [
		local_n.population,
		local_n.gold,
		rep_tag,
		int(round(disp_hap)),
		protest_tag,
		local_n.army_power,
		local_n.navy_power,
		local_n.air_force_power,
		local_n.occupied_cells_count,
		local_n.policy_points,
		ruin_tag,
		truce_tag,
		blockade_tag
	]

	# 선택된 타깃 국가 정보 갱신
	var tid := continent_view.selected_target_nation_id
	if GameManager.nations.has(tid):
		var t: NationData = GameManager.nations[tid]
		var is_neighbor := local_n.neighbor_ids.has(tid)
		var target_mil := t.army_power + t.navy_power + t.air_force_power
		var forecast_note := ""
		if tid != local_n.nation_id and not t.is_collapsed:
			var fc := GameManager.evaluate_battle_forecast(local_n.nation_id, tid, "army")
			forecast_note = "\n⚔️ 육군전 예측: 공격 %d vs 방어 %d → %s" % [
				int(round(float(fc["atk"]))),
				int(round(float(fc["def"]))),
				str(fc["label"])
			]
		var lost_b := t.get_lost_city_blocks_count()
		var my_occ_b := t.get_blocks_occupied_by(local_n.nation_id)
		var occ_note := ""
		if t.occupied_by_nation_id == local_n.nation_id:
			occ_note = "\n🏴 [완전 합병됨 (내 점령령) — 수탈/기지화/자치반환 가능!]"
		elif my_occ_b > 0:
			occ_note = "\n🏴 [내 군대 점령: %d/9 구역 (시청 함락 시 완전 합병)]" % my_occ_b
		elif lost_b > 0:
			occ_note = "\n🏴 [도시 점령 진행: %d/9 구역 피점령]" % lost_b
		var revenge_note := "\n[복수 버프: 반격 시 공격+50%, 피해 2배]" if local_n.revenge_buff_targets.has(tid) else ""
		var proj_cnt: int = local_n.joint_projects_by_neighbor.get(tid, []).size()
		target_info_label.text = "대상: [%s] (%s)\n관계: %s | 해안:%s | 상태:%s\n인구 %d | 금 %dG | 행복 %d%% | 프로젝트 %d/3\n군사 %d (육%d/해%d/공%d)%s%s%s" % [
			t.nation_name,
			t.theme_profile.theme_name,
			"내 국가" if tid == local_n.nation_id else ("인접국" if is_neighbor else "원거리"),
			"O" if t.is_coastal else "X",
			"폐허(생산0)" if t.is_devastated_ruin else ("교전중" if t.is_at_war() else "평화"),
			t.population,
			t.gold,
			int(round(t.get_displayed_happiness())),
			proj_cnt,
			target_mil,
			t.army_power,
			t.navy_power,
			t.air_force_power,
			forecast_note,
			occ_note,
			revenge_note
		]

	# 멸망/피점령 상태일 때만 [지하 저항군 결집 / 독립 봉기] 버튼 활성화
	if btn_resistance:
		if local_n.is_collapsed:
			btn_resistance.visible = true
			if local_n.resistance_cooldown_timer > 0.0:
				btn_resistance.disabled = true
				btn_resistance.text = "✊ 지하 저항군 결집 (%d%% · 대기 %ds)" % [
					local_n.independence_progress,
					int(ceil(local_n.resistance_cooldown_timer))
				]
			elif local_n.independence_progress >= 68:
				btn_resistance.disabled = false
				btn_resistance.text = "🔥 독립 봉기 선언! (%d%% → 부활)" % local_n.independence_progress
			else:
				btn_resistance.disabled = false
				btn_resistance.text = "✊ 지하 저항군 결집 (%d%% / 100%%)" % local_n.independence_progress
		else:
			btn_resistance.visible = false

	# 자국이 폐허 상태이고 대상국이 폐허 이웃이 아니면 [자국 전후 복구] 모드로 전환
	var target_is_ruin_other := GameManager.nations.has(tid) and tid != local_n.nation_id and (GameManager.nations[tid] as NationData).is_devastated_ruin
	if btn_peace_aid:
		if local_n.is_devastated_ruin and not target_is_ruin_other:
			btn_peace_aid.text = "🛠️ 자국 전후 자력 복구 (60G)"
		else:
			btn_peace_aid.text = "인도적 구호·복구 (70G)"

	# 병력 증강 버튼 실시간 비용 표시
	if btn_rec_army:
		btn_rec_army.text = "+육군(%dG)" % GameManager.get_recruit_cost(local_n, "army")
	if btn_rec_navy:
		btn_rec_navy.text = "+해군(%dG)" % GameManager.get_recruit_cost(local_n, "navy")
		btn_rec_navy.disabled = not local_n.is_coastal
	if btn_rec_air:
		btn_rec_air.text = "+공군(%dG)" % GameManager.get_recruit_cost(local_n, "air_force")
		btn_rec_air.disabled = not local_n.has_skill("mil_force_2")

	# 군사 작전 버튼: 8초 재정비 쿨타임 및 최소 병력 조건 표시
	var atk_cd := local_n.attack_cooldown_timer
	var cd_suffix := (" (재정비 %ds)" % int(ceil(atk_cd))) if atk_cd > 0.0 else ""
	if btn_war_army:
		btn_war_army.disabled = (atk_cd > 0.0) or (local_n.army_power < 4)
		btn_war_army.text = ("육군 진격 · 점령 (60G)" + cd_suffix) if local_n.army_power >= 4 else "육군 진격 (육군 4+ 필요)"
	if btn_war_navy:
		btn_war_navy.disabled = (atk_cd > 0.0) or (local_n.navy_power < 4)
		btn_war_navy.text = ("해군 봉쇄 · 상륙 (85G+)" + cd_suffix) if local_n.navy_power >= 4 else "해군 상륙 (해군 4+ 필요)"
	if btn_war_air:
		btn_war_air.disabled = (atk_cd > 0.0) or (not local_n.has_skill("mil_force_2")) or (local_n.air_force_power < 4)
		if not local_n.has_skill("mil_force_2"):
			btn_war_air.text = "공군 폭격 (입체 작전 필요)"
		elif local_n.air_force_power < 4:
			btn_war_air.text = "공군 폭격 (공군 4+ 필요)"
		else:
			btn_war_air.text = "공군 초토화 폭격 (120G)" + cd_suffix

	if btn_pol_agitate:
		var agit_cd := local_n.agitation_cooldown_timer
		btn_pol_agitate.disabled = (not local_n.has_skill("pol_prop_1")) or (agit_cd > 0.0)
		if not local_n.has_skill("pol_prop_1"):
			btn_pol_agitate.text = "정치적 선동 (언론 장악 필요)"
		elif agit_cd > 0.0:
			btn_pol_agitate.text = "정치적 선동 (대기 %ds)" % int(ceil(agit_cd))
		else:
			btn_pol_agitate.text = "정치적 선동 (언론 장악)"

	# 점령 통치 버튼은 실제로 내가 해당 대상국(tid)을 전쟁으로 점령한 구역이 있을 때만 활성화!
	var can_occ := GameManager.can_use_occupation_policy(local_n.nation_id, tid)
	if btn_occ_exploit:
		var cd := float(local_n.exploit_cooldowns.get(tid, 0.0))
		btn_occ_exploit.disabled = (not can_occ) or (cd > 0.0)
		btn_occ_exploit.text = ("💰수탈(%ds)" % int(ceil(cd))) if (can_occ and cd > 0.0) else "💰점령수탈"
	if btn_occ_garrison:
		btn_occ_garrison.disabled = not can_occ
	if btn_occ_liberate:
		btn_occ_liberate.disabled = not can_occ


## 전쟁 비율이나 기후 재앙에 따라 대륙 하늘 밝기 전환 (평화: 화사한 빛 vs 전쟁: 어두운 잿빛 하늘)
func _refresh_world_atmosphere() -> void:
	var local_n := GameManager.get_local_nation()
	if GameManager.climate_refugee_crisis_active or GameManager.global_pollution_halved:
		sky_modulate.color = Color(0.68, 0.62, 0.60)
	elif local_n.is_at_war() or local_n.is_devastated_ruin:
		sky_modulate.color = Color(0.84, 0.72, 0.70)
	else:
		sky_modulate.color = Color(1.0, 1.0, 1.0)


# =============================================================================
# 우측 액션 버튼 핸들러
# =============================================================================

func _sync_if_host(res: Dictionary) -> void:
	if bool(res.get("ok", false)) and NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_snapshot(GameManager.build_world_snapshot())


func _on_pressed_resistance() -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("underground_resistance", {})
		return
	var res := GameManager.action_underground_resistance(GameManager.local_player_nation_id)
	if not res["ok"]:
		narration_bar.show_narration("지하 저항군 안내", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	continent_view.refresh_territory_pixels()
	_refresh_world_atmosphere()
	_refresh_hud()


func _on_pressed_peace_project() -> void:
	var p_name := PROJECT_NAMES[_project_cycle_idx % PROJECT_NAMES.size()]
	_project_cycle_idx += 1
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("peace_project", {"target_id": continent_view.selected_target_nation_id, "project_name": p_name})
		return
	var res := GameManager.action_build_joint_project(
		GameManager.local_player_nation_id,
		continent_view.selected_target_nation_id,
		p_name
	)
	if not res["ok"]:
		narration_bar.show_narration("외교 안내", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _on_pressed_peace_aid() -> void:
	var local_n := GameManager.get_local_nation()
	var tid := continent_view.selected_target_nation_id
	var target_is_ruin_other := GameManager.nations.has(tid) and tid != local_n.nation_id and (GameManager.nations[tid] as NationData).is_devastated_ruin
	if local_n.is_devastated_ruin and not target_is_ruin_other:
		if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
			NetworkManager.request_action_on_host("self_reconstruct", {})
			return
		var res_self := GameManager.action_self_reconstruct(GameManager.local_player_nation_id)
		if not res_self["ok"]:
			narration_bar.show_narration("전후 복구 안내", "⚠️ " + str(res_self["reason"]), local_n.archetype)
		_sync_if_host(res_self)
		_refresh_hud()
		return

	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("peace_aid", {"target_id": tid})
		return
	var res := GameManager.action_send_humanitarian_aid(
		GameManager.local_player_nation_id,
		tid
	)
	if not res["ok"]:
		narration_bar.show_narration("인도적 구호 안내", "⚠️ " + str(res["reason"]), local_n.archetype)
	_sync_if_host(res)
	_refresh_hud()


func _on_pressed_peace_mediate() -> void:
	var target_id := continent_view.selected_target_nation_id
	if not GameManager.nations.has(target_id):
		return
	var target: NationData = GameManager.nations[target_id]
	var other_id := -1
	if not target.at_war_with.is_empty():
		other_id = target.at_war_with[0]
	else:
		for nid: int in GameManager.nations.keys():
			var n: NationData = GameManager.nations[nid]
			if not n.at_war_with.is_empty():
				target_id = nid
				other_id = n.at_war_with[0]
				break
	if other_id < 0:
		narration_bar.show_narration("평화 중재 안내", "현재 대륙에 교전 중인 국가가 없습니다. 평화가 유지되고 있습니다!", GameManager.get_local_nation().archetype)
		return

	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("peace_mediate", {"target_id": target_id, "other_id": other_id})
		return
	var res := GameManager.action_mediate_peace_truce(GameManager.local_player_nation_id, target_id, other_id)
	if not res["ok"]:
		narration_bar.show_narration("평화 중재 안내", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _on_pressed_peace_festival() -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("peace_festival", {"target_id": continent_view.selected_target_nation_id})
		return
	var res := GameManager.action_hold_cultural_festival(
		GameManager.local_player_nation_id,
		continent_view.selected_target_nation_id
	)
	if not res["ok"]:
		narration_bar.show_narration("문화 축제 안내", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _execute_recruit_action(unit_type: String) -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("recruit_military", {"unit_type": unit_type})
		return
	var res := GameManager.action_recruit_military(GameManager.local_player_nation_id, unit_type)
	narration_bar.show_narration("군사 편성", ("✅ " if res["ok"] else "⚠️ ") + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _execute_military_action(unit_type: String) -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("military_strike", {"target_id": continent_view.selected_target_nation_id, "unit_type": unit_type})
		return
	var res := GameManager.action_launch_military_strike(
		GameManager.local_player_nation_id,
		continent_view.selected_target_nation_id,
		unit_type
	)
	if not res["ok"]:
		narration_bar.show_narration("작전 통제실", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _on_pressed_political_agitation() -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("political_agitate", {"target_id": continent_view.selected_target_nation_id})
		return
	var res := GameManager.action_political_agitation(
		GameManager.local_player_nation_id,
		continent_view.selected_target_nation_id
	)
	if not res["ok"]:
		narration_bar.show_narration("내각 보고", "⚠️ " + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()


func _execute_occupation_policy(target_id: int, policy_type: String) -> void:
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("occupation_policy", {"target_id": target_id, "policy_type": policy_type})
		return
	var res := GameManager.action_occupation_policy(GameManager.local_player_nation_id, target_id, policy_type)
	narration_bar.show_narration("점령지 통치", ("✅ " if res["ok"] else "⚠️ ") + str(res["reason"]), GameManager.get_local_nation().archetype)
	_sync_if_host(res)
	_refresh_hud()
	continent_view.refresh_territory_pixels()
	_refresh_hud()
