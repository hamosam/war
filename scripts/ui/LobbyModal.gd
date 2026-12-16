class_name LobbyModal
extends Control
## <잿빛 왕관 (The Ashen Crown)> 메인 진입 로비 (다크 네이비·골드 아크릴 카드 + 키아트 배너 스타일)
## - 배경: 대륙 일러스트(lobby_continent_bg.jpg) + 딥 네이비 비네팅
## - 상단: 타이틀/부제 + 우측 상단 [게임 방법 1분 요약] / [소리 켜기·끄기]
## - 중앙 3갈래 카드: 혼자 체험하기(싱글/AI) | 학급 방 참가하기(학생용) | 학급 방 만들기(교사용)
## - 하단: 핵심 룰 한 줄 요약

signal start_offline_requested(nation_count: int, archetype_idx: int)

var _tex_bg: Texture2D = preload("res://assets/ui/lobby_continent_bg.jpg")
var _tex_solo: Texture2D = preload("res://assets/ui/card_solo_ai.jpg")
var _tex_student: Texture2D = preload("res://assets/ui/card_student_join.jpg")
var _tex_teacher: Texture2D = preload("res://assets/ui/card_teacher_host.jpg")
var _font_title: Font = preload("res://assets/ui/lobby_title_font.tres")
var _font_body: Font = preload("res://assets/ui/lobby_body_font.tres")

var status_label: Label
var sound_btn: Button
var back_btn: Button

# 카드 1: 혼자 체험하기
var _solo_nation_count: int = 12
var _solo_count_label: Label
var _solo_preset_btns: Dictionary = {}
var _solo_trait_id: int = -1
var _solo_trait_btns: Dictionary = {}

# 카드 2: 학생 참가
var student_input_box: VBoxContainer
var student_wait_box: VBoxContainer
var code_edit: LineEdit
var name_edit: LineEdit
var join_btn: Button
var student_wait_list_rtl: RichTextLabel
var student_leave_btn: Button

# 카드 3: 교사용 방 만들기
var host_locked_box: VBoxContainer
var host_manage_box: VBoxContainer
var open_host_btn: Button
var room_code_badge: Label
var count_spin: SpinBox
var ai_fill_check: CheckBox
var host_player_list_rtl: RichTextLabel
var host_start_btn: Button
var disconnect_btn: Button

# 팝업: 교사 인증 & 1분 게임 방법 요약
var _auth_modal: Control
var _auth_pw_edit: LineEdit
var _auth_error_label: Label
var _help_modal: Control

var _root_margin: MarginContainer
var _cards_grid: GridContainer
var _title_lbl: Label
var _sub_lbl: Label


func _ready() -> void:
	visible = false
	_build_ui()
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.connection_status_changed.connect(_on_status_changed)
	NetworkManager.room_code_ready.connect(_on_room_code_ready)
	NetworkManager.simulation_started_from_host.connect(func(_c: int, _s: int, _a: Dictionary):
		visible = false
		GameManager.is_teacher_paused = false
	)
	get_viewport().size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()


func open_modal(is_boot: bool = false) -> void:
	z_index = 60
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = true
	if back_btn:
		back_btn.visible = not is_boot
	if is_boot:
		GameManager.is_teacher_paused = true
	_update_responsive_layout()
	_refresh_ui_state()
	_on_lobby_updated(NetworkManager.connected_players)


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var lobby_theme := Theme.new()
	lobby_theme.default_font = _font_body
	theme = lobby_theme

	# 1. 대륙 일러스트 배경 + 딥 네이비 비네팅
	var bg_rect := TextureRect.new()
	bg_rect.texture = _tex_bg
	bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg_rect)

	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.07, 0.14, 0.58)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 36)
	_root_margin.add_theme_constant_override("margin_right", 36)
	_root_margin.add_theme_constant_override("margin_top", 18)
	_root_margin.add_theme_constant_override("margin_bottom", 16)
	add_child(_root_margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 14)
	_root_margin.add_child(main_vbox)

	# -------------------------------------------------------------------------
	# 1. 상단 바: 우측 작은 버튼 + 중앙 타이틀 & 부제
	# -------------------------------------------------------------------------
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	main_vbox.add_child(top_bar)

	var spacer_left := Control.new()
	spacer_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(spacer_left)

	var help_btn := Button.new()
	help_btn.text = "❓ 게임 방법 1분 요약"
	_style_btn(help_btn, Color("#162238"), Color("#8A7248"), Color("#FDE68A"), 13)
	help_btn.pressed.connect(func(): _help_modal.visible = true)
	top_bar.add_child(help_btn)

	sound_btn = Button.new()
	sound_btn.text = "🔊 소리 켜짐"
	_style_btn(sound_btn, Color("#162238"), Color("#8A7248"), Color("#FDE68A"), 13)
	sound_btn.pressed.connect(_on_toggle_sound)
	top_bar.add_child(sound_btn)

	back_btn = Button.new()
	back_btn.text = "✕ 게임으로 돌아가기"
	back_btn.visible = false
	_style_btn(back_btn, Color("#4A2024"), Color("#B95A62"), Color("#FFE4E6"), 13)
	back_btn.pressed.connect(func():
		visible = false
		GameManager.is_teacher_paused = false
	)
	top_bar.add_child(back_btn)

	var title_vbox := VBoxContainer.new()
	title_vbox.add_theme_constant_override("separation", 4)
	main_vbox.add_child(title_vbox)

	_title_lbl = Label.new()
	_title_lbl.text = "👑 잿빛 왕관 (The Ashen Crown)"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_lbl.add_theme_font_override("font", _font_title)
	_title_lbl.add_theme_color_override("font_color", Color("#FFF3CC"))
	_title_lbl.add_theme_color_override("font_outline_color", Color("#080D1A"))
	_title_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_title_lbl.add_theme_constant_override("outline_size", 6)
	_title_lbl.add_theme_constant_override("shadow_offset_y", 3)
	_title_lbl.add_theme_font_size_override("font_size", 40)
	title_vbox.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.text = "\"평화와 전쟁의 갈림길 — 21년 뒤 우리가 받게 될 영수증은?\""
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_lbl.add_theme_font_override("font", _font_title)
	_sub_lbl.add_theme_color_override("font_color", Color("#FDE68A"))
	_sub_lbl.add_theme_color_override("font_outline_color", Color("#080D1A"))
	_sub_lbl.add_theme_constant_override("outline_size", 4)
	_sub_lbl.add_theme_font_size_override("font_size", 17)
	title_vbox.add_child(_sub_lbl)

	# -------------------------------------------------------------------------
	# 2. 중앙 3갈래 진입 카드 (가로 3열 / 모바일 세로 1열 스크롤 자동 전환)
	# -------------------------------------------------------------------------
	var cards_scroll := ScrollContainer.new()
	cards_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_vbox.add_child(cards_scroll)

	_cards_grid = GridContainer.new()
	_cards_grid.columns = 3
	_cards_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards_grid.add_theme_constant_override("h_separation", 20)
	_cards_grid.add_theme_constant_override("v_separation", 16)
	cards_scroll.add_child(_cards_grid)

	_build_solo_card(_cards_grid)
	_build_student_card(_cards_grid)
	_build_teacher_card(_cards_grid)

	# -------------------------------------------------------------------------
	# 3. 하단 핵심 룰 한 줄 요약 & 연결 상태
	# -------------------------------------------------------------------------
	var bottom_panel := PanelContainer.new()
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = Color(0.05, 0.08, 0.15, 0.88)
	b_style.border_color = Color(0.99, 0.90, 0.54, 0.28)
	b_style.set_border_width_all(1)
	b_style.set_corner_radius_all(8)
	b_style.content_margin_left = 18
	b_style.content_margin_right = 18
	b_style.content_margin_top = 10
	b_style.content_margin_bottom = 10
	bottom_panel.add_theme_stylebox_override("panel", b_style)
	main_vbox.add_child(bottom_panel)

	var b_vbox := VBoxContainer.new()
	b_vbox.add_theme_constant_override("separation", 3)
	bottom_panel.add_child(b_vbox)

	var rule_lbl := Label.new()
	rule_lbl.text = "🤝 공동 프로젝트·구호·문화 축제로 <푸른 왕관>을 지키거나, ⚔️ 군비·점령·선동의 끝에서 <잿빛 왕관>을 마주하게 됩니다."
	rule_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rule_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule_lbl.add_theme_font_override("font", _font_title)
	rule_lbl.add_theme_color_override("font_color", Color("#FDE68A"))
	rule_lbl.add_theme_font_size_override("font_size", 15)
	b_vbox.add_child(rule_lbl)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 12)
	b_vbox.add_child(status_row)

	var version_lbl := Label.new()
	version_lbl.text = GameManager.APP_VERSION
	version_lbl.custom_minimum_size = Vector2(100, 0)
	version_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	version_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
	version_lbl.add_theme_font_size_override("font_size", 12)
	status_row.add_child(version_lbl)

	status_label = Label.new()
	status_label.text = "연결 상태: 대기 중 (원하는 모드를 선택하세요)"
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color("#94A3B8"))
	status_label.add_theme_font_size_override("font_size", 12)
	status_row.add_child(status_label)

	var credit_lbl := Label.new()
	credit_lbl.text = "출처: 하모쌤"
	credit_lbl.custom_minimum_size = Vector2(100, 0)
	credit_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	credit_lbl.add_theme_color_override("font_color", Color("#CBD5E1"))
	credit_lbl.add_theme_font_size_override("font_size", 12)
	status_row.add_child(credit_lbl)

	_build_teacher_auth_modal()
	_build_help_modal()


func _update_responsive_layout() -> void:
	var vp := get_viewport_rect().size
	if vp.x <= 0.0:
		return
	var is_portrait := vp.y > vp.x or vp.x < 960.0
	if _cards_grid:
		_cards_grid.columns = 1 if is_portrait else 3
	if _root_margin:
		var side := 14 if is_portrait else 36
		_root_margin.add_theme_constant_override("margin_left", side)
		_root_margin.add_theme_constant_override("margin_right", side)
	if _title_lbl:
		_title_lbl.add_theme_font_size_override("font_size", 26 if is_portrait else 35)
	if _sub_lbl:
		_sub_lbl.add_theme_font_size_override("font_size", 13 if is_portrait else 16)


func _create_art_card(art_tex: Texture2D, sub_text: String, title_text: String, accent_col: Color) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.051, 0.082, 0.149, 0.90) # #0d1526
	sb.border_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.45)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	card.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	card.add_theme_stylebox_override("panel", sb)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 0)
	card.add_child(root_vb)

	# 상단 키아트 배너 (144px)
	var banner := Control.new()
	banner.custom_minimum_size = Vector2(0, 144)
	banner.clip_contents = true
	root_vb.add_child(banner)

	var img := TextureRect.new()
	img.texture = art_tex
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner.add_child(img)

	# 하단 어두운 그라데이션 오버레이
	var grad_tex := GradientTexture2D.new()
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.051, 0.082, 0.149, 0.10), Color(0.051, 0.082, 0.149, 0.95)])
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.5, 0.0)
	grad_tex.fill_to = Vector2(0.5, 1.0)
	var grad_rect := TextureRect.new()
	grad_rect.texture = grad_tex
	grad_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner.add_child(grad_rect)

	var title_pad := MarginContainer.new()
	title_pad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	title_pad.grow_vertical = Control.GROW_DIRECTION_BEGIN
	title_pad.add_theme_constant_override("margin_left", 18)
	title_pad.add_theme_constant_override("margin_right", 18)
	title_pad.add_theme_constant_override("margin_bottom", 10)
	banner.add_child(title_pad)

	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 2)
	title_pad.add_child(tvb)

	var sub_l := Label.new()
	sub_l.text = sub_text
	sub_l.add_theme_color_override("font_color", accent_col)
	sub_l.add_theme_font_size_override("font_size", 12)
	tvb.add_child(sub_l)

	var tit_l := Label.new()
	tit_l.text = title_text
	tit_l.add_theme_font_override("font", _font_title)
	tit_l.add_theme_color_override("font_color", Color("#FAF6EE"))
	tit_l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	tit_l.add_theme_constant_override("shadow_offset_y", 2)
	tit_l.add_theme_font_size_override("font_size", 22)
	tvb.add_child(tit_l)

	# 본문 여백 컨테이너
	var body_pad := MarginContainer.new()
	body_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_left", 18)
	body_pad.add_theme_constant_override("margin_right", 18)
	body_pad.add_theme_constant_override("margin_top", 12)
	body_pad.add_theme_constant_override("margin_bottom", 16)
	root_vb.add_child(body_pad)

	var body_vb := VBoxContainer.new()
	body_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_vb.add_theme_constant_override("separation", 10)
	body_pad.add_child(body_vb)

	return {"card": card, "body": body_vb}


func _build_solo_card(parent: Container) -> void:
	var built := _create_art_card(_tex_solo, "싱글 / AI 모드 · 로그인·비밀번호 없음", "🤖 혼자 체험하기", Color("#FCD34D"))
	parent.add_child(built["card"])
	var vb: VBoxContainer = built["body"]

	# 국가 수 조절 (- [12] + 및 프리셋)
	var cnt_hdr := HBoxContainer.new()
	vb.add_child(cnt_hdr)
	var cnt_lbl := Label.new()
	cnt_lbl.text = "참여 국가 수 (2~40)"
	cnt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cnt_lbl.add_theme_color_override("font_color", Color("#E2E8F0"))
	cnt_lbl.add_theme_font_size_override("font_size", 13)
	cnt_hdr.add_child(cnt_lbl)

	var step_row := HBoxContainer.new()
	step_row.add_theme_constant_override("separation", 6)
	cnt_hdr.add_child(step_row)

	var minus_btn := Button.new()
	minus_btn.text = "－"
	minus_btn.custom_minimum_size = Vector2(30, 28)
	_style_btn(minus_btn, Color("#1E293B"), Color("#475569"), Color("#F8FAFC"), 13)
	minus_btn.pressed.connect(func(): _set_solo_count(_solo_nation_count - 1))
	step_row.add_child(minus_btn)

	_solo_count_label = Label.new()
	_solo_count_label.text = "12국"
	_solo_count_label.custom_minimum_size = Vector2(46, 0)
	_solo_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_solo_count_label.add_theme_color_override("font_color", Color("#FDE68A"))
	_solo_count_label.add_theme_font_size_override("font_size", 14)
	step_row.add_child(_solo_count_label)

	var plus_btn := Button.new()
	plus_btn.text = "＋"
	plus_btn.custom_minimum_size = Vector2(30, 28)
	_style_btn(plus_btn, Color("#1E293B"), Color("#475569"), Color("#F8FAFC"), 13)
	plus_btn.pressed.connect(func(): _set_solo_count(_solo_nation_count + 1))
	step_row.add_child(plus_btn)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	vb.add_child(preset_row)
	for p_cnt: int in [6, 12, 24, 40]:
		var pb := Button.new()
		pb.text = "%d국" % p_cnt
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.pressed.connect(func(): _set_solo_count(p_cnt))
		preset_row.add_child(pb)
		_solo_preset_btns[p_cnt] = pb

	# 내 국가 성향 선택
	var arch_lbl := Label.new()
	arch_lbl.text = "내 국가 성향 선택"
	arch_lbl.add_theme_color_override("font_color", Color("#E2E8F0"))
	arch_lbl.add_theme_font_size_override("font_size", 13)
	vb.add_child(arch_lbl)

	var trait_grid := GridContainer.new()
	trait_grid.columns = 2
	trait_grid.add_theme_constant_override("h_separation", 6)
	trait_grid.add_theme_constant_override("v_separation", 6)
	vb.add_child(trait_grid)

	var traits := [
		[-1, "🎲 랜덤 배정"],
		[ThemeProfile.Archetype.AGRI_WELFARE, "🌾 농업·복지"],
		[ThemeProfile.Archetype.INDUSTRY_WAR, "⚙️ 산업·전시"],
		[ThemeProfile.Archetype.TECH_TRADE, "🔬 기술·무역"],
		[ThemeProfile.Archetype.PROPAGANDA_REGIME, "📢 언론·선동"]
	]
	for t: Array in traits:
		var tid: int = t[0]
		var tb := Button.new()
		tb.text = str(t[1])
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(func(): _set_solo_trait(tid))
		trait_grid.add_child(tb)
		_solo_trait_btns[tid] = tb

	_set_solo_count(12)
	_set_solo_trait(-1)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	var start_btn := Button.new()
	start_btn.text = "▶ 클릭 한 번으로 바로 시작"
	start_btn.custom_minimum_size = Vector2(0, 46)
	_style_btn(start_btn, Color("#D97706"), Color("#FCD34D"), Color("#0F172A"), 15)
	start_btn.pressed.connect(func():
		if NetworkManager.is_multiplayer_active:
			NetworkManager.disconnect_classroom()
		visible = false
		GameManager.is_teacher_paused = false
		start_offline_requested.emit(_solo_nation_count, _solo_trait_id)
	)
	vb.add_child(start_btn)


func _set_solo_count(val: int) -> void:
	_solo_nation_count = clampi(val, 2, 40)
	_solo_count_label.text = "%d국" % _solo_nation_count
	for k: int in _solo_preset_btns.keys():
		var b: Button = _solo_preset_btns[k]
		if k == _solo_nation_count:
			_style_btn(b, Color("#78350F"), Color("#FCD34D"), Color("#FEF3C7"), 12)
		else:
			_style_btn(b, Color("#1E293B"), Color("#334155"), Color("#CBD5E1"), 12)


func _set_solo_trait(tid: int) -> void:
	_solo_trait_id = tid
	for k: int in _solo_trait_btns.keys():
		var b: Button = _solo_trait_btns[k]
		if k == _solo_trait_id:
			_style_btn(b, Color("#1E3A5F"), Color("#FCD34D"), Color("#FEF3C7"), 12)
		else:
			_style_btn(b, Color("#151F33"), Color("#334155"), Color("#CBD5E1"), 12)


func _build_student_card(parent: Container) -> void:
	var built := _create_art_card(_tex_student, "학생 전용 · 비밀번호 없음", "🧑‍🎓 학급 방 참가하기", Color("#7DD3FC"))
	parent.add_child(built["card"])
	var vb: VBoxContainer = built["body"]

	student_input_box = VBoxContainer.new()
	student_input_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	student_input_box.add_theme_constant_override("separation", 10)
	vb.add_child(student_input_box)

	var desc := Label.new()
	desc.text = "선생님이 알려준 4자리 방 코드와 모둠명(이름)을 입력하세요."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#94A3B8"))
	desc.add_theme_font_size_override("font_size", 13)
	student_input_box.add_child(desc)

	var code_lbl := Label.new()
	code_lbl.text = "4자리 방 코드"
	code_lbl.add_theme_color_override("font_color", Color("#E2E8F0"))
	code_lbl.add_theme_font_size_override("font_size", 13)
	student_input_box.add_child(code_lbl)

	code_edit = LineEdit.new()
	code_edit.placeholder_text = "예: 4829"
	code_edit.max_length = 4
	code_edit.custom_minimum_size = Vector2(0, 38)
	_style_line_edit(code_edit)
	student_input_box.add_child(code_edit)

	var name_lbl := Label.new()
	name_lbl.text = "모둠명 / 이름"
	name_lbl.add_theme_color_override("font_color", Color("#E2E8F0"))
	name_lbl.add_theme_font_size_override("font_size", 13)
	student_input_box.add_child(name_lbl)

	name_edit = KoreanLineEdit.new()
	name_edit.placeholder_text = "예: 1모둠 / 김민수"
	name_edit.custom_minimum_size = Vector2(0, 38)
	_style_line_edit(name_edit)
	if OS.has_feature("web"):
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 6)
		name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_row.add_child(name_edit)
		var web_ime_btn := Button.new()
		web_ime_btn.text = "⌨️"
		web_ime_btn.tooltip_text = "브라우저 기본 한글 입력창 열기"
		web_ime_btn.custom_minimum_size = Vector2(40, 38)
		_style_btn(web_ime_btn, Color("#1E293B"), Color("#64748B"), Color("#F8FAFC"), 14)
		web_ime_btn.pressed.connect(func():
			var cur := name_edit.text.replace("'", "\\'")
			var res: Variant = JavaScriptBridge.eval("window.prompt('모둠명 또는 이름을 입력하세요:', '%s')" % cur)
			if res != null:
				name_edit.text = str(res)
		)
		name_row.add_child(web_ime_btn)
		student_input_box.add_child(name_row)
	else:
		student_input_box.add_child(name_edit)

	var team_preset_row := HBoxContainer.new()
	team_preset_row.add_theme_constant_override("separation", 4)
	student_input_box.add_child(team_preset_row)
	for t_idx: int in range(1, 7):
		var tb := Button.new()
		tb.text = "%d모둠" % t_idx
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_btn(tb, Color("#151F33"), Color("#334155"), Color("#CBD5E1"), 11)
		tb.pressed.connect(func(): name_edit.text = "%d모둠" % t_idx)
		team_preset_row.add_child(tb)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	student_input_box.add_child(spacer)

	join_btn = Button.new()
	join_btn.text = "🚪 방 코드로 입장하기"
	join_btn.custom_minimum_size = Vector2(0, 46)
	_style_btn(join_btn, Color("#0284C7"), Color("#7DD3FC"), Color("#FFFFFF"), 15)
	join_btn.pressed.connect(func():
		var code := code_edit.text.strip_edges()
		if code.length() != 4:
			status_label.text = "⚠️ 4자리 숫자 방 코드를 정확히 입력해 주세요."
			return
		var student_name := name_edit.text.strip_edges()
		if student_name.is_empty():
			status_label.text = "⚠️ 모둠명 또는 이름을 입력해 주세요."
			return
		var res := NetworkManager.join_classroom_game(code, student_name, NetworkManager.DEFAULT_RELAY_URL)
		status_label.text = "연결 상태: " + str(res.get("reason", ""))
		_refresh_ui_state()
	)
	student_input_box.add_child(join_btn)

	# 입장 후 대기 화면
	student_wait_box = VBoxContainer.new()
	student_wait_box.visible = false
	student_wait_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	student_wait_box.add_theme_constant_override("separation", 8)
	vb.add_child(student_wait_box)

	var wait_banner := Label.new()
	wait_banner.text = "⏳ 선생님 시작 대기 중... (곧 시뮬레이션이 시작됩니다)"
	wait_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wait_banner.add_theme_color_override("font_color", Color("#7DD3FC"))
	wait_banner.add_theme_font_size_override("font_size", 14)
	student_wait_box.add_child(wait_banner)

	student_wait_list_rtl = RichTextLabel.new()
	student_wait_list_rtl.bbcode_enabled = true
	student_wait_list_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	student_wait_list_rtl.add_theme_color_override("default_color", Color("#E2E8F0"))
	student_wait_list_rtl.add_theme_font_size_override("normal_font_size", 13)
	student_wait_box.add_child(student_wait_list_rtl)

	student_leave_btn = Button.new()
	student_leave_btn.text = "🔌 방에서 나가기"
	student_leave_btn.custom_minimum_size = Vector2(0, 40)
	_style_btn(student_leave_btn, Color("#7F1D1D"), Color("#F87171"), Color("#FFFFFF"), 14)
	student_leave_btn.pressed.connect(func():
		NetworkManager.disconnect_classroom()
		_refresh_ui_state()
	)
	student_wait_box.add_child(student_leave_btn)


func _build_teacher_card(parent: Container) -> void:
	var built := _create_art_card(_tex_teacher, "교사 인증 비밀번호 필요", "🎓 학급 방 만들기", Color("#C4B5FD"))
	parent.add_child(built["card"])
	var vb: VBoxContainer = built["body"]

	host_locked_box = VBoxContainer.new()
	host_locked_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host_locked_box.add_theme_constant_override("separation", 10)
	vb.add_child(host_locked_box)

	var desc := Label.new()
	desc.text = "교사 인증을 통과하면 4자리 학급 방 코드가 발급됩니다. 접속한 학생 명단을 확인한 뒤 전체 수업을 동시에 시작할 수 있습니다."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#94A3B8"))
	desc.add_theme_font_size_override("font_size", 13)
	host_locked_box.add_child(desc)

	var info_box := PanelContainer.new()
	var ib_sb := StyleBoxFlat.new()
	ib_sb.bg_color = Color(0.08, 0.12, 0.22, 0.9)
	ib_sb.border_color = Color(0.77, 0.71, 0.99, 0.25)
	ib_sb.set_border_width_all(1)
	ib_sb.set_corner_radius_all(6)
	ib_sb.content_margin_left = 12
	ib_sb.content_margin_right = 12
	ib_sb.content_margin_top = 10
	ib_sb.content_margin_bottom = 10
	info_box.add_theme_stylebox_override("panel", ib_sb)
	host_locked_box.add_child(info_box)

	var info_lbl := Label.new()
	info_lbl.text = "• 별도 서버·IP 설정 없이 즉시 연결\n• 2~40명 학급 모둠 동시 접속 지원\n• 빈 국가는 AI가 자동으로 채움"
	info_lbl.add_theme_color_override("font_color", Color("#CBD5E1"))
	info_lbl.add_theme_font_size_override("font_size", 12)
	info_box.add_child(info_lbl)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host_locked_box.add_child(spacer)

	open_host_btn = Button.new()
	open_host_btn.text = "🔐 교사용 학급 방 개설"
	open_host_btn.custom_minimum_size = Vector2(0, 46)
	_style_btn(open_host_btn, Color("#5B21B6"), Color("#C4B5FD"), Color("#FFFFFF"), 15)
	open_host_btn.pressed.connect(_open_teacher_auth_modal)
	host_locked_box.add_child(open_host_btn)

	# 인증 후 교사 관리 화면
	host_manage_box = VBoxContainer.new()
	host_manage_box.visible = false
	host_manage_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host_manage_box.add_theme_constant_override("separation", 8)
	vb.add_child(host_manage_box)

	var code_panel := PanelContainer.new()
	var cp_style := StyleBoxFlat.new()
	cp_style.bg_color = Color("#1E1B4B")
	cp_style.border_color = Color("#FCD34D")
	cp_style.set_border_width_all(2)
	cp_style.set_corner_radius_all(6)
	cp_style.content_margin_left = 10
	cp_style.content_margin_right = 10
	cp_style.content_margin_top = 6
	cp_style.content_margin_bottom = 6
	code_panel.add_theme_stylebox_override("panel", cp_style)
	host_manage_box.add_child(code_panel)

	room_code_badge = Label.new()
	room_code_badge.text = "🔑 방 코드: ----"
	room_code_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_code_badge.add_theme_color_override("font_color", Color("#FCD34D"))
	room_code_badge.add_theme_font_size_override("font_size", 22)
	code_panel.add_child(room_code_badge)

	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 6)
	host_manage_box.add_child(opt_row)
	var cnt_l := Label.new()
	cnt_l.text = "국가 수:"
	cnt_l.add_theme_color_override("font_color", Color("#E2E8F0"))
	cnt_l.add_theme_font_size_override("font_size", 13)
	opt_row.add_child(cnt_l)

	count_spin = SpinBox.new()
	count_spin.min_value = 2
	count_spin.max_value = 40
	count_spin.value = 12
	opt_row.add_child(count_spin)

	ai_fill_check = CheckBox.new()
	ai_fill_check.text = "빈 국가 AI"
	ai_fill_check.button_pressed = true
	ai_fill_check.add_theme_color_override("font_color", Color("#E2E8F0"))
	ai_fill_check.add_theme_font_size_override("font_size", 12)
	opt_row.add_child(ai_fill_check)

	host_player_list_rtl = RichTextLabel.new()
	host_player_list_rtl.bbcode_enabled = true
	host_player_list_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host_player_list_rtl.add_theme_color_override("default_color", Color("#E2E8F0"))
	host_player_list_rtl.add_theme_font_size_override("normal_font_size", 13)
	host_manage_box.add_child(host_player_list_rtl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	host_manage_box.add_child(btn_row)

	host_start_btn = Button.new()
	host_start_btn.text = "🚀 전체 수업 시작"
	host_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_start_btn.custom_minimum_size = Vector2(0, 42)
	_style_btn(host_start_btn, Color("#15803D"), Color("#86EFAC"), Color("#FFFFFF"), 14)
	host_start_btn.pressed.connect(func():
		var cnt := maxi(int(count_spin.value), NetworkManager.connected_players.size())
		NetworkManager.broadcast_start_simulation(cnt, randi(), ai_fill_check.button_pressed)
		visible = false
		GameManager.is_teacher_paused = false
	)
	btn_row.add_child(host_start_btn)

	disconnect_btn = Button.new()
	disconnect_btn.text = "🔌 닫기"
	disconnect_btn.custom_minimum_size = Vector2(76, 42)
	_style_btn(disconnect_btn, Color("#7F1D1D"), Color("#F87171"), Color("#FFFFFF"), 13)
	disconnect_btn.pressed.connect(func():
		NetworkManager.disconnect_classroom()
		_refresh_ui_state()
	)
	btn_row.add_child(disconnect_btn)


func _build_teacher_auth_modal() -> void:
	_auth_modal = Control.new()
	_auth_modal.visible = false
	_auth_modal.z_index = 70
	_auth_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_auth_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_auth_modal)

	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.04, 0.08, 0.78)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_auth_modal.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_auth_modal.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 270)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0F172A")
	sb.border_color = Color("#C4B5FD")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	card.add_child(mv)

	var title := Label.new()
	title.text = "🔐 교사 인증 비밀번호 확인"
	title.add_theme_color_override("font_color", Color("#FAF6EE"))
	title.add_theme_font_size_override("font_size", 19)
	mv.add_child(title)

	var guide := Label.new()
	guide.text = "학급 멀티플레이 방을 개설하려면 교사용 비밀번호를 입력해 주세요."
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.add_theme_color_override("font_color", Color("#CBD5E1"))
	guide.add_theme_font_size_override("font_size", 14)
	mv.add_child(guide)

	_auth_pw_edit = LineEdit.new()
	_auth_pw_edit.secret = true
	_auth_pw_edit.placeholder_text = "교사 인증 비밀번호를 입력하세요"
	_auth_pw_edit.custom_minimum_size = Vector2(0, 40)
	_style_line_edit(_auth_pw_edit)
	_auth_pw_edit.text_submitted.connect(func(_t: String): _submit_teacher_password())
	mv.add_child(_auth_pw_edit)

	_auth_error_label = Label.new()
	_auth_error_label.visible = false
	_auth_error_label.text = "비밀번호가 일치하지 않습니다. 다시 확인해 주세요."
	_auth_error_label.add_theme_color_override("font_color", Color("#F87171"))
	_auth_error_label.add_theme_font_size_override("font_size", 13)
	mv.add_child(_auth_error_label)

	var btn_hbox := HBoxContainer.new()
	btn_hbox.alignment = BoxContainer.ALIGNMENT_END
	btn_hbox.add_theme_constant_override("separation", 10)
	mv.add_child(btn_hbox)

	var cancel_btn := Button.new()
	cancel_btn.text = "취소"
	cancel_btn.custom_minimum_size = Vector2(96, 36)
	_style_btn(cancel_btn, Color("#334155"), Color("#64748B"), Color("#F8FAFC"), 14)
	cancel_btn.pressed.connect(func(): _auth_modal.visible = false)
	btn_hbox.add_child(cancel_btn)

	var ok_btn := Button.new()
	ok_btn.text = "확인"
	ok_btn.custom_minimum_size = Vector2(110, 36)
	_style_btn(ok_btn, Color("#5B21B6"), Color("#C4B5FD"), Color("#FFFFFF"), 14)
	ok_btn.pressed.connect(_submit_teacher_password)
	btn_hbox.add_child(ok_btn)


func _build_help_modal() -> void:
	_help_modal = Control.new()
	_help_modal.visible = false
	_help_modal.z_index = 75
	_help_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_help_modal)

	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.04, 0.08, 0.78)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_modal.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_modal.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(640, 380)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0F172A")
	sb.border_color = Color("#FCD34D")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	card.add_child(mv)

	var title := Label.new()
	title.text = "❓ 게임 방법 1분 요약"
	title.add_theme_color_override("font_color", Color("#FDE68A"))
	title.add_theme_font_size_override("font_size", 21)
	mv.add_child(title)

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rtl.add_theme_color_override("default_color", Color("#E2E8F0"))
	rtl.add_theme_font_size_override("normal_font_size", 14)
	rtl.text = """[b]1. 목표:[/b] 21년 동안 우리 나라를 이끌며 [color=#7DD3FC][b]<푸른 왕관(평화·공동 번영)>[/b][/color]을 지킬지, 전쟁과 선동 끝에 [color=#F87171][b]<잿빛 왕관(파멸의 역설)>[/b][/color]을 맞을지 선택합니다.

[b]2. 외교·평화 행동:[/b] 이웃 나라를 클릭해 [b]공동 프로젝트(평화의 다리·학교·발전소)[/b], [b]인도적 구호[/b], [b]평화 중재[/b], [b]문화 축제[/b]를 열면 번영과 행복도가 오릅니다.

[b]3. 군사·점령·선동:[/b] [b]육군·해군·공군[/b]을 증강해 침공하거나 [b]정치적 선동[/b]을 할 수 있지만, 전쟁은 땅을 초토화시키고 모두가 패배하는 잿빛 결말을 앞당깁니다.

[b]4. 21년 최종 영수증:[/b] 시뮬레이션 종료 후, 우리 학급이 선택한 역사의 청구서(인구·행복·폐허율·왕관 결과)를 함께 확인합니다."""
	mv.add_child(rtl)

	var close_b := Button.new()
	close_b.text = "확인 (닫기)"
	close_b.custom_minimum_size = Vector2(140, 38)
	_style_btn(close_b, Color("#D97706"), Color("#FCD34D"), Color("#0F172A"), 14)
	close_b.pressed.connect(func(): _help_modal.visible = false)
	mv.add_child(close_b)


func _on_toggle_sound() -> void:
	var muted := not AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, muted)
	sound_btn.text = "🔇 소리 꺼짐" if muted else "🔊 소리 켜짐"


func _open_teacher_auth_modal() -> void:
	_auth_pw_edit.text = ""
	_auth_error_label.visible = false
	_auth_modal.visible = true
	_auth_pw_edit.grab_focus()


func _submit_teacher_password() -> void:
	if NetworkManager.verify_teacher_password(_auth_pw_edit.text):
		_auth_modal.visible = false
		_start_host_room()
	else:
		_auth_error_label.visible = true
		_auth_pw_edit.select_all()
		_auth_pw_edit.grab_focus()


func _start_host_room() -> void:
	var res := NetworkManager.host_classroom_game("교사(호스트)", NetworkManager.DEFAULT_RELAY_URL)
	status_label.text = "연결 상태: " + str(res.get("reason", ""))
	_refresh_ui_state()


func _style_line_edit(le: LineEdit) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#162238")
	sb.border_color = Color("#475569")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	le.add_theme_stylebox_override("normal", sb)
	le.add_theme_color_override("font_color", Color("#F8FAFC"))
	le.add_theme_color_override("font_placeholder_color", Color("#64748B"))


func _style_btn(btn: Button, bg: Color, border: Color, fg: Color, fsize: int = 14) -> void:
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_font_size_override("font_size", fsize)
	var mk := func(c: Color, b: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.border_color = b
		s.set_border_width_all(2)
		s.set_corner_radius_all(6)
		s.content_margin_left = 10
		s.content_margin_right = 10
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	btn.add_theme_stylebox_override("normal", mk.call(bg, border))
	btn.add_theme_stylebox_override("hover", mk.call(bg.lightened(0.08), border.lightened(0.1)))
	btn.add_theme_stylebox_override("pressed", mk.call(bg.darkened(0.12), border))
	btn.add_theme_stylebox_override("disabled", mk.call(bg.darkened(0.45), border.darkened(0.45)))


func _refresh_ui_state() -> void:
	var is_active := NetworkManager.is_multiplayer_active
	var is_host := is_active and NetworkManager.is_host
	var is_student := is_active and not NetworkManager.is_host

	student_input_box.visible = not is_student
	student_wait_box.visible = is_student

	host_locked_box.visible = not is_host
	host_manage_box.visible = is_host

	var is_host_ready := is_host and NetworkManager.ws_connected
	host_start_btn.disabled = not is_host_ready
	disconnect_btn.disabled = not is_active

	if is_host and NetworkManager.room_code != "":
		room_code_badge.text = "🔑 방 코드: %s" % NetworkManager.room_code
	else:
		room_code_badge.text = "🔑 방 코드: ----"


func _on_room_code_ready(code: String) -> void:
	room_code_badge.text = "🔑 방 코드: %s" % code
	_refresh_ui_state()


func _on_status_changed(text: String, _is_conn: bool) -> void:
	status_label.text = "연결 상태: " + text
	_refresh_ui_state()


func _on_lobby_updated(players: Dictionary) -> void:
	_refresh_ui_state()
	var lines: Array[String] = []
	for uid_var: Variant in players.keys():
		var p: Dictionary = players[uid_var]
		var role_tag := "[color=#FCD34D][b]🎓 교사[/b][/color]" if bool(p.get("is_host", false)) else "[color=#7DD3FC]🧑‍🎓 학생[/color]"
		var nid := int(p.get("nation_id", -1))
		var my_tag := " [b](나)[/b]" if str(uid_var) == NetworkManager.local_uid else ""
		var slot_str := ("국가 #%d" % (nid + 1)) if nid >= 0 else "대기 중"
		lines.append("• %s  [b]%s[/b]%s — %s" % [
			role_tag,
			str(p.get("name", "참여자")),
			my_tag,
			slot_str
		])

	var joined := "\n".join(lines) if not lines.is_empty() else "(접속 대기 중인 친구가 아직 없습니다)"
	if student_wait_list_rtl:
		student_wait_list_rtl.text = "[b]접속 중인 학급 친구들 (%d명):[/b]\n%s" % [players.size(), joined]
	if host_player_list_rtl:
		host_player_list_rtl.text = "[b]학생 명단 (%d명 접속):[/b]\n%s" % [players.size(), joined]
