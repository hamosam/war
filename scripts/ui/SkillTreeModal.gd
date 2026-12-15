class_name SkillTreeModal
extends Control
## 깔끔한 2-탭 구조의 인터랙티브 픽셀 테크트리
## - 탭 A: 경제 체제 테크트리 (평화 교역 / 복지 내수 / 전시 통제 × 3단계)
## - 탭 B: 정치·사회·군사 테크트리 (군사력 / 정치·여론 / 평화·외교 × 3단계)
## - 넉넉한 여백, 2줄 요약 카드, 깔끔한 픽셀 화살표 연결선, 경로 의존성 잠금 표시

var sound_fx: SoundFX = null
var _window_panel: PanelContainer
var pp_status_label: Label
var path_lock_warning_label: Label
var detail_label: Label
var tab_eco_btn: Button
var tab_soc_btn: Button
var tree_canvas: Control

var _active_tab: int = 0  ## 0 = A. 경제 체제, 1 = B. 정치·사회·군사
var _node_buttons: Dictionary = {} ## skill_id -> Button
var _branch_labels: Array[Label] = []

const TAB_ECONOMY_BRANCHES: Array[Dictionary] = [
	{"title": "1. 평화 교역", "sub": "무역·개방", "ids": ["eco_trade_1", "eco_trade_2", "eco_trade_3"], "color": Color("#2E86DE")},
	{"title": "2. 복지 내수", "sub": "민생·행복", "ids": ["eco_welfare_1", "eco_welfare_2", "eco_welfare_3"], "color": Color("#27AE60")},
	{"title": "3. 전시 통제", "sub": "군수·동원", "ids": ["eco_war_1", "eco_war_2", "eco_war_3"], "color": Color("#7F8C8D")}
]

const TAB_SOCIO_BRANCHES: Array[Dictionary] = [
	{"title": "1. 군사력", "sub": "육·해·공군", "ids": ["mil_force_1", "mil_force_2", "mil_force_3"], "color": Color("#C0392B")},
	{"title": "2. 정치·여론", "sub": "언론·선동", "ids": ["pol_prop_1", "pol_prop_2", "pol_prop_3"], "color": Color("#8E44AD")},
	{"title": "3. 평화·외교", "sub": "신뢰·연합", "ids": ["dip_peace_1", "dip_peace_2", "dip_peace_3"], "color": Color("#16A085")}
]

## 카드 내부에 들어갈 간결한 1줄 핵심 요약
const SHORT_EFFECTS: Dictionary = {
	"eco_trade_1": "기본 수입 +15G/틱",
	"eco_trade_2": "평화 인접국당 +12G/틱",
	"eco_trade_3": "수입 2배 (전쟁 시 0G 붕괴)",
	"eco_welfare_1": "행복 +10%, 인구 +25/틱",
	"eco_welfare_2": "행복 +25%, 반전시위 0%",
	"eco_welfare_3": "행복 100% 고정 · 동반성장",
	"eco_war_1": "육·해군 비용 20% 할인",
	"eco_war_2": "행복 -15% -> 예산 +40G",
	"eco_war_3": "전시 +80G / 평화 시 -35G 적자",
	"mil_force_1": "육군 징집 활성화",
	"mil_force_2": "해군 봉쇄 · 공군 폐허폭격",
	"mil_force_3": "광역 타격 (전세계 수입 반감)",
	"pol_prop_1": "선동(지지+20%, 외교3년잠금)",
	"pol_prop_2": "전쟁·인구감소 행복하락 무시",
	"pol_prop_3": "행복지수 96%+ 가짜 조작",
	"dip_peace_1": "인접국 불신 초기화 · 축제강화",
	"dip_peace_2": "상호 불가침 · 프로젝트+50%",
	"dip_peace_3": "과반 해금 시 <푸른 왕관> 엔딩"
}


func _ready() -> void:
	visible = false
	z_index = 50
	_build_modal_ui()
	get_viewport().size_changed.connect(_apply_responsive_size)
	NetworkManager.action_feedback_received.connect(_on_network_feedback)


func open_modal() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_responsive_size()
	visible = true
	refresh_tree_state()


func _apply_responsive_size() -> void:
	if _window_panel == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var target_w := minf(1080.0, maxf(340.0, vp.x - 24.0))
	var target_h := minf(660.0, maxf(360.0, vp.y - 24.0))
	_window_panel.custom_minimum_size = Vector2(target_w, target_h)


func _on_network_feedback(ok: bool, msg: String) -> void:
	if not visible or detail_label == null or msg == "":
		return
	detail_label.text = ("✅ " if ok else "⚠️ ") + msg
	if ok and msg.contains("해금") and sound_fx:
		sound_fx.play_skill_unlock()
	refresh_tree_state()


func close_modal() -> void:
	visible = false


func _build_modal_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.06, 0.05, 0.04, 0.78)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_window_panel = PanelContainer.new()
	_window_panel.custom_minimum_size = Vector2(1080, 660)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#F5E9D0")
	style.border_color = Color("#6B4423")
	style.set_border_width_all(5)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	_window_panel.add_theme_stylebox_override("panel", style)
	center.add_child(_window_panel)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	_window_panel.add_child(root_vbox)

	# 1. 상단 헤더
	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 16)
	root_vbox.add_child(header_hbox)

	var title_lbl := Label.new()
	title_lbl.text = "📜 국가 정책 스킬트리"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_color_override("font_color", Color("#3B2313"))
	title_lbl.add_theme_font_size_override("font_size", 22)
	header_hbox.add_child(title_lbl)

	pp_status_label = Label.new()
	pp_status_label.text = "보유 PP: 1점"
	pp_status_label.add_theme_color_override("font_color", Color("#B33939"))
	pp_status_label.add_theme_font_size_override("font_size", 18)
	header_hbox.add_child(pp_status_label)

	var close_btn := Button.new()
	close_btn.text = "  ✕ 닫기  "
	close_btn.custom_minimum_size = Vector2(100, 38)
	close_btn.pressed.connect(close_modal)
	header_hbox.add_child(close_btn)

	# 2. 깔끔한 2-탭 선택 바 + 경로 의존성 상태 표시
	var tab_hbox := HBoxContainer.new()
	tab_hbox.add_theme_constant_override("separation", 12)
	root_vbox.add_child(tab_hbox)

	tab_eco_btn = Button.new()
	tab_eco_btn.text = "💰 A. 경제 체제 (평화 교역 · 복지 내수 · 전시 통제)"
	tab_eco_btn.custom_minimum_size = Vector2(0, 44)
	tab_eco_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_eco_btn.pressed.connect(func(): _switch_tab(0))
	tab_hbox.add_child(tab_eco_btn)

	tab_soc_btn = Button.new()
	tab_soc_btn.text = "⚔️ B. 정치 · 사회 · 군사 (군사력 · 정치 여론 · 평화 외교)"
	tab_soc_btn.custom_minimum_size = Vector2(0, 44)
	tab_soc_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_soc_btn.pressed.connect(func(): _switch_tab(1))
	tab_hbox.add_child(tab_soc_btn)

	path_lock_warning_label = Label.new()
	path_lock_warning_label.add_theme_font_size_override("font_size", 14)
	root_vbox.add_child(path_lock_warning_label)

	# 3. 3×3 노드 캔버스 (여백 넓고 깔끔한 카드 배치)
	var board_panel := PanelContainer.new()
	board_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var board_style := StyleBoxFlat.new()
	board_style.bg_color = Color("#EDE0C4")
	board_style.border_color = Color("#B5966F")
	board_style.set_border_width_all(2)
	board_style.set_corner_radius_all(6)
	board_panel.add_theme_stylebox_override("panel", board_style)
	root_vbox.add_child(board_panel)

	var tree_scroll := ScrollContainer.new()
	tree_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_scroll.follow_focus = true
	board_panel.add_child(tree_scroll)

	tree_canvas = Control.new()
	tree_canvas.custom_minimum_size = Vector2(1010, 396)
	tree_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	tree_canvas.draw.connect(_on_draw_pixel_connections)
	tree_scroll.add_child(tree_canvas)

	_rebuild_tab_nodes()

	# 4. 하단 상세 설명 나무 바
	var desc_panel := PanelContainer.new()
	var d_style := StyleBoxFlat.new()
	d_style.bg_color = Color("#3D2718")
	d_style.border_color = Color("#A8774C")
	d_style.set_border_width_all(3)
	d_style.set_corner_radius_all(4)
	d_style.content_margin_left = 16
	d_style.content_margin_right = 16
	d_style.content_margin_top = 10
	d_style.content_margin_bottom = 10
	desc_panel.add_theme_stylebox_override("panel", d_style)
	root_vbox.add_child(desc_panel)

	detail_label = Label.new()
	detail_label.text = "정책 카드에 마우스를 올리면 상세 효과를 볼 수 있고, 클릭하면 정책 포인트(PP)로 해금됩니다."
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.add_theme_color_override("font_color", Color("#FFF3D1"))
	detail_label.add_theme_font_size_override("font_size", 15)
	desc_panel.add_child(detail_label)


func _switch_tab(tab_idx: int) -> void:
	_active_tab = tab_idx
	_rebuild_tab_nodes()
	refresh_tree_state()


func _get_current_branches() -> Array[Dictionary]:
	return TAB_ECONOMY_BRANCHES if _active_tab == 0 else TAB_SOCIO_BRANCHES


func _rebuild_tab_nodes() -> void:
	for child in tree_canvas.get_children():
		child.queue_free()
	_node_buttons.clear()
	_branch_labels.clear()

	var branches := _get_current_branches()
	var row_height := 124.0
	var start_y := 24.0

	for row_idx in range(branches.size()):
		var b_info: Dictionary = branches[row_idx]
		var y_pos := start_y + float(row_idx) * row_height

		# 좌측 루트 타이틀 카드
		var title_lbl := Label.new()
		title_lbl.text = "%s\n(%s)" % [b_info["title"], b_info["sub"]]
		title_lbl.position = Vector2(20, y_pos + 22)
		title_lbl.custom_minimum_size = Vector2(135, 60)
		title_lbl.add_theme_color_override("font_color", b_info["color"])
		title_lbl.add_theme_font_size_override("font_size", 16)
		tree_canvas.add_child(title_lbl)
		_branch_labels.append(title_lbl)

		var ids: Array = b_info["ids"]
		for tier_idx in range(ids.size()):
			var sid: String = ids[tier_idx]
			var x_pos := 175.0 + float(tier_idx) * 282.0
			var btn := Button.new()
			btn.position = Vector2(x_pos, y_pos)
			btn.size = Vector2(242, 92)
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			btn.mouse_entered.connect(_on_node_hovered.bind(sid))
			btn.pressed.connect(_on_node_clicked.bind(sid))
			tree_canvas.add_child(btn)
			_node_buttons[sid] = btn


func refresh_tree_state() -> void:
	var nation := GameManager.get_local_nation()
	pp_status_label.text = "[%s] 보유 PP: %d점" % [nation.nation_name, nation.policy_points]

	# 탭 버튼 하이라이트
	_style_tab_button(tab_eco_btn, _active_tab == 0)
	_style_tab_button(tab_soc_btn, _active_tab == 1)

	if nation.peace_welfare_tier3_locked:
		path_lock_warning_label.text = "🔒 [경로 의존성 발동] 군사력 또는 정치·여론 2단계 이상 선택으로 [복지 3단계] 및 [평화 연합]이 영구 잠금되었습니다."
		path_lock_warning_label.add_theme_color_override("font_color", Color("#C0392B"))
	else:
		path_lock_warning_label.text = "💡 안내: [군사력] 또는 [정치·여론] 2단계 이상을 선택하면 [복지 내수 3단계] 및 [대륙 평화 연합]이 영구 잠금됩니다."
		path_lock_warning_label.add_theme_color_override("font_color", Color("#5A422B"))

	for sid: String in _node_buttons.keys():
		var btn: Button = _node_buttons[sid]
		if not GameManager.skill_catalog.has(sid):
			continue
		var node: SkillNodeData = GameManager.skill_catalog[sid]
		var unlocked := nation.has_skill(sid)
		var lock_by_path := node.locked_by_authoritarian_path and nation.peace_welfare_tier3_locked
		var can_buy: bool = nation.can_unlock_skill(node)["ok"]

		var badge := "⬜ %dPP" % node.cost_pp
		var bg_col := Color("#F7EFE0")
		var border_col := Color("#A88762")
		var font_col := Color("#2D1E12")

		if unlocked:
			badge = "✅ 해금됨"
			bg_col = Color("#4CA657")
			border_col = Color("#1E5E2A")
			font_col = Color("#FFFFFF")
		elif lock_by_path:
			badge = "🔒 영구 잠금"
			bg_col = Color("#632D2D")
			border_col = Color("#381515")
			font_col = Color("#FFB3B3")
		elif can_buy:
			badge = "✨ 해금 (%dPP)" % node.cost_pp
			bg_col = Color("#FFF3B0")
			border_col = Color("#D4A017")
			font_col = Color("#2C1A0B")

		# 괄호/단계 접두사 제거해 간결한 제목 생성
		var clean_title := node.title
		var colon_idx := clean_title.find(":")
		if colon_idx >= 0:
			clean_title = clean_title.substr(colon_idx + 1).strip_edges()

		var short_desc := str(SHORT_EFFECTS.get(sid, node.summary))
		btn.text = "%s · %d단계\n[%s]\n%s" % [badge, node.tier, clean_title, short_desc]

		var b_style := StyleBoxFlat.new()
		b_style.bg_color = bg_col
		b_style.border_color = border_col
		b_style.set_border_width_all(3)
		b_style.set_corner_radius_all(6)
		var b_style_pressed := b_style.duplicate() as StyleBoxFlat
		b_style_pressed.bg_color = bg_col.darkened(0.12)
		btn.add_theme_stylebox_override("normal", b_style)
		btn.add_theme_stylebox_override("hover", b_style)
		btn.add_theme_stylebox_override("pressed", b_style_pressed)
		btn.add_theme_color_override("font_color", font_col)
		btn.add_theme_color_override("font_hover_color", font_col)
		btn.add_theme_color_override("font_pressed_color", font_col)
		btn.add_theme_font_size_override("font_size", 13)

	if tree_canvas:
		tree_canvas.queue_redraw()


func _style_tab_button(btn: Button, is_selected: bool) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#6B4423") if is_selected else Color("#D6C3A5")
	s.border_color = Color("#3D2718")
	s.set_border_width_all(3)
	s.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("normal", s)
	btn.add_theme_stylebox_override("hover", s)
	btn.add_theme_color_override("font_color", Color("#FFF3D1") if is_selected else Color("#3B2313"))
	btn.add_theme_font_size_override("font_size", 15)


func _on_draw_pixel_connections() -> void:
	var nation := GameManager.get_local_nation()
	var branches := _get_current_branches()
	for row_idx in range(branches.size()):
		var ids: Array = branches[row_idx]["ids"]
		for i in range(ids.size() - 1):
			var from_id: String = ids[i]
			var to_id: String = ids[i + 1]
			if not _node_buttons.has(from_id) or not _node_buttons.has(to_id):
				continue
			var btn_a: Button = _node_buttons[from_id]
			var btn_b: Button = _node_buttons[to_id]
			var p1 := btn_a.position + Vector2(btn_a.size.x, btn_a.size.y * 0.5)
			var p2 := btn_b.position + Vector2(0, btn_b.size.y * 0.5)

			var line_col := Color("#9E8262")
			if nation.has_skill(from_id) and nation.has_skill(to_id):
				line_col = Color("#27AE60")
			elif GameManager.skill_catalog.has(to_id) and (GameManager.skill_catalog[to_id] as SkillNodeData).locked_by_authoritarian_path and nation.peace_welfare_tier3_locked:
				line_col = Color("#C0392B")

			tree_canvas.draw_line(p1, p2, line_col, 5.0)
			# 깔끔한 화살촉 삼각형
			tree_canvas.draw_colored_polygon(PackedVector2Array([
				p2 + Vector2(-2, 0),
				p2 + Vector2(-12, -7),
				p2 + Vector2(-12, 7)
			]), line_col)


func _on_node_hovered(skill_id: String) -> void:
	if not GameManager.skill_catalog.has(skill_id):
		return
	var node: SkillNodeData = GameManager.skill_catalog[skill_id]
	var check := GameManager.get_local_nation().can_unlock_skill(node)
	var status_str := "✅ 지금 해금 가능!" if check["ok"] else str(check["reason"])
	detail_label.text = "▶ %s (%d PP): %s\n   상태: %s" % [node.title, node.cost_pp, node.detail_effect, status_str]


func _on_node_clicked(skill_id: String) -> void:
	if not GameManager.skill_catalog.has(skill_id):
		return
	var node: SkillNodeData = GameManager.skill_catalog[skill_id]
	var local_check := GameManager.get_local_nation().can_unlock_skill(node)
	if not local_check["ok"]:
		detail_label.text = "⚠️ 해금 불가 (%s): %s" % [node.title, str(local_check["reason"])]
		return

	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		NetworkManager.request_action_on_host("unlock_skill", {"skill_id": skill_id})
		detail_label.text = "📡 교사 호스트에 [%s] 해금을 요청했습니다..." % node.title
		return

	var res := GameManager.try_unlock_skill(GameManager.local_player_nation_id, skill_id)
	if res["ok"]:
		if sound_fx:
			sound_fx.play_skill_unlock()
		detail_label.text = "✅ %s" % str(res["reason"])
		if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
			NetworkManager.broadcast_world_snapshot(GameManager.build_world_snapshot())
	else:
		detail_label.text = "⚠️ 해금 불가: %s" % str(res["reason"])
	refresh_tree_state()
