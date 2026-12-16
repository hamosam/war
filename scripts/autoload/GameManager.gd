extends Node
## <잿빛 왕관 (The Ashen Crown)> 중앙 게임 매니저 (Autoload: GameManager)
## - 실시간 21년 타이머 (현실 120초 = 1년, 5초마다 자원/인구 틱, 1년마다 PP +1)
## - 교사용 제어 (전체 일시정지 Pause 및 1x/2x 배속 조절)
## - 2~40명 동적 대륙 국가 상태 관리 및 AI 모둠 자동 의사결정
## - 적극적 평화 액션 4종 & 역설적 전쟁 메커니즘 3종
## - 21년 종료 또는 대륙 평화 연합 달성 시 <전쟁의 영수증> vs <평화의 영수증> 엔딩 분기

const APP_VERSION: String = "v1.1.0" ## 업데이트 시 여기 버전만 바꾸면 로비/게임 하단에 자동 반영

signal year_changed(new_year: int, era_phase: int, era_title: String)
signal resource_tick_processed(tick_index: int)
signal time_updated(current_year: int, year_progress: float, total_remaining_sec: float)
signal teacher_control_changed(is_paused: bool, speed_scale: float)
signal narration_requested(speaker_title: String, message: String, archetype: int)
signal skill_unlocked(nation_id: int, skill_id: String)
signal war_declared(attacker_id: int, defender_id: int, defender_archetype: int)
signal battle_occurred(payload: Dictionary)
signal peace_action_executed(payload: Dictionary)
signal nation_collapsed(nation_id: int, archetype: int, reason: String)
signal global_crisis_triggered(crisis_type: String, description: String)
signal game_ended(ending_receipt: Dictionary)

enum EraPhase {
	ERA_1_PROSPERITY = 1,       ## 1~7년: 번영기
	ERA_2_COMPETITION = 2,      ## 8~14년: 갈등·군비 경쟁 또는 협력기
	ERA_3_CLIMAX = 3            ## 15~21년: 전면전·파멸 또는 평화 연합 완성
}

enum EndingType {
	ASHEN_CROWN_WAR_RECEIPT = 0,  ## <잿빛 왕관 — 전쟁의 영수증>
	BLUE_CROWN_PEACE_RECEIPT = 1  ## <푸른 왕관 — 평화의 영수증>
}

const MAX_YEARS: int = 21
const REAL_SECONDS_PER_YEAR: float = 120.0   ## 현실 2분(120초) = 게임 내 1년 (총 42분)
const RESOURCE_TICK_INTERVAL: float = 5.0    ## 5초마다 골드/인구 자동 누적

## 게임 진행 상태
var is_match_running: bool = false
var is_teacher_paused: bool = false
var speed_multiplier: float = 1.0            ## 교사용 배속 (1.0x, 2.0x 등)

var current_year: int = 1
var current_era: EraPhase = EraPhase.ERA_1_PROSPERITY
var elapsed_game_seconds: float = 0.0
var _year_accum_seconds: float = 0.0
var _tick_accum_seconds: float = 0.0
var _ai_accum_seconds: float = 0.0
var total_ticks_elapsed: int = 0

## 참여 국가 및 맵 데이터 (2~40개국)
var participant_count: int = 12
var local_player_nation_id: int = 0
var nations: Dictionary = {}                 ## nation_id (int) -> NationData
var skill_catalog: Dictionary = {}           ## skill_id (String) -> SkillNodeData
var theme_presets: Dictionary = {}           ## Archetype -> ThemeProfile
var map_data: Dictionary = {}
var _territory_revision: int = 1             ## 영토 셀이 실제로 변경될 때만 증가
var _last_broadcast_terr_rev: int = -1       ## 호스트가 마지막으로 RLE 송신한 영토 리비전
var _last_sent_nation_states: Dictionary = {} ## Delta 스냅샷용 직전 브로드캐스트 국가 상태 캐시
var _client_terr_rev: int = -1               ## 클라이언트가 마지막으로 반영한 영토 리비전

## 전 대륙 글로벌 역설/평화 지표
var total_battles_count: int = 0
var total_peace_actions_count: int = 0
var global_pollution_halved: bool = false    ## [전략 병기] 해금 시 전 세계 수입 반감
var climate_refugee_crisis_active: bool = false ## 누적 전투 비율 초과 시 기후 재앙/난민 발동
var peace_union_achieved: bool = false       ## [대륙 평화 연합] 과반수 해금 여부


func _ready() -> void:
	skill_catalog = SkillNodeData.build_all_skill_nodes()
	theme_presets = ThemeProfile.get_all_presets()


## 새 학급 시뮬레이션 세션 시작 (N = 2~40명)
func start_new_simulation(p_nation_count: int = 12, p_seed: int = 20261124, p_ai_enabled: bool = true) -> void:
	_ai_sim_enabled = p_ai_enabled
	participant_count = clampi(p_nation_count, 2, 40)
	map_data = MapGenerator.generate_continent(participant_count, p_seed)
	nations = map_data["nations"]
	local_player_nation_id = 0

	current_year = 1
	current_era = EraPhase.ERA_1_PROSPERITY
	elapsed_game_seconds = 0.0
	_year_accum_seconds = 0.0
	_tick_accum_seconds = 0.0
	_ai_accum_seconds = 0.0
	total_ticks_elapsed = 0
	_territory_revision += 1
	_last_broadcast_terr_rev = -1
	_last_sent_nation_states.clear()
	_client_terr_rev = _territory_revision

	total_battles_count = 0
	total_peace_actions_count = 0
	global_pollution_halved = false
	climate_refugee_crisis_active = false
	peace_union_achieved = false

	is_teacher_paused = false
	speed_multiplier = 1.0
	is_match_running = true

	year_changed.emit(current_year, current_era, get_era_title(current_era))
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_snapshot()
	narration_requested.emit(
		"왕실 조언자",
		"제1년 번영기가 밝았습니다. %d개 나라가 대륙에 자리 잡았습니다. 협력과 군비 중 어떤 길을 택하시겠습니까?" % participant_count,
		get_local_nation().archetype
	)


func _process(delta: float) -> void:
	if not is_match_running or is_teacher_paused:
		return

	var scaled_delta := delta * speed_multiplier

	# 국가별 강제 휴전 · 선동 잠금 · 봉쇄 · 공격 쿨타임은 클라이언트 UI에서도 1초 멈춤 없이 부드럽게 차감
	for nid: int in nations.keys():
		var n: NationData = nations[nid]
		if n.is_collapsed:
			if n.resistance_cooldown_timer > 0.0:
				n.resistance_cooldown_timer = maxf(0.0, n.resistance_cooldown_timer - scaled_delta)
			continue
		if n.forced_truce_timer > 0.0:
			n.forced_truce_timer = maxf(0.0, n.forced_truce_timer - scaled_delta)
		if n.peace_diplomacy_lock_timer > 0.0:
			n.peace_diplomacy_lock_timer = maxf(0.0, n.peace_diplomacy_lock_timer - scaled_delta)
		if n.naval_blockade_timer > 0.0:
			n.naval_blockade_timer = maxf(0.0, n.naval_blockade_timer - scaled_delta)
		if n.attack_cooldown_timer > 0.0:
			n.attack_cooldown_timer = maxf(0.0, n.attack_cooldown_timer - scaled_delta)
		if n.agitation_cooldown_timer > 0.0:
			n.agitation_cooldown_timer = maxf(0.0, n.agitation_cooldown_timer - scaled_delta)
		if not n.exploit_cooldowns.is_empty():
			for t_key: Variant in n.exploit_cooldowns.keys():
				var rem: float = maxf(0.0, float(n.exploit_cooldowns[t_key]) - scaled_delta)
				if rem <= 0.0:
					n.exploit_cooldowns.erase(t_key)
				else:
					n.exploit_cooldowns[t_key] = rem

	# 멀티플레이어 클라이언트(학생)는 호스트의 상태 스냅샷을 수신하여 경제/AI/연도 동기화
	if NetworkManager.is_multiplayer_active and not NetworkManager.is_host:
		return

	elapsed_game_seconds += scaled_delta
	_year_accum_seconds += scaled_delta
	_tick_accum_seconds += scaled_delta
	_ai_accum_seconds += scaled_delta

	# 5초마다 골드·인구 틱(Tick) 자동 수급
	while _tick_accum_seconds >= RESOURCE_TICK_INTERVAL:
		_tick_accum_seconds -= RESOURCE_TICK_INTERVAL
		_process_global_resource_tick()

	# 4초마다 다른 모둠(AI 국가)들의 실시간 외교/스킬/전쟁 의사결정 실행
	while _ai_accum_seconds >= 4.0:
		_ai_accum_seconds -= 4.0
		_process_ai_nations()

	# 1년(현실 120초) 경과 시 연도 증가 및 정책 포인트(PP) +1 지급
	while _year_accum_seconds >= REAL_SECONDS_PER_YEAR:
		_year_accum_seconds -= REAL_SECONDS_PER_YEAR
		_advance_one_year()
		if not is_match_running:
			return

	var year_progress := clampf(_year_accum_seconds / REAL_SECONDS_PER_YEAR, 0.0, 1.0)
	var total_duration := float(MAX_YEARS) * REAL_SECONDS_PER_YEAR
	var remaining := maxf(0.0, total_duration - elapsed_game_seconds)
	time_updated.emit(current_year, year_progress, remaining)


# =============================================================================
# 교사용 호스트 제어 (일시정지 및 1x/2x 배속 조절)
# =============================================================================

func set_teacher_pause(paused: bool) -> void:
	is_teacher_paused = paused
	teacher_control_changed.emit(is_teacher_paused, speed_multiplier)
	if is_teacher_paused:
		narration_requested.emit(
			"교사 호스트 알림",
			"[수업 토의 시간] 화면이 일시정지되었습니다. 현재 대륙의 상황과 선택의 결과를 모둠별로 이야기해 봅시다.",
			get_local_nation().archetype
		)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_snapshot()


func toggle_teacher_pause() -> void:
	set_teacher_pause(not is_teacher_paused)


func set_time_scale(new_scale: float) -> void:
	speed_multiplier = clampf(new_scale, 0.5, 10.0)
	teacher_control_changed.emit(is_teacher_paused, speed_multiplier)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_snapshot()


# =============================================================================
# 시간 / 틱 / 시대(Era) 전환
# =============================================================================

func _process_global_resource_tick() -> void:
	total_ticks_elapsed += 1
	for nid: int in nations.keys():
		var nation: NationData = nations[nid]
		var was_collapsed := nation.is_collapsed
		nation.process_resource_tick(
			nations,
			skill_catalog,
			global_pollution_halved,
			climate_refugee_crisis_active
		)
		if not was_collapsed and nation.is_collapsed:
			_cleanup_collapsed_nation_ties(nation.nation_id)
			_emit_nation_collapsed(nation)

	resource_tick_processed.emit(total_ticks_elapsed)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		if total_ticks_elapsed % 5 == 0:
			_last_sent_nation_states.clear()
		NetworkManager.broadcast_world_snapshot()


func _advance_one_year() -> void:
	if current_year >= MAX_YEARS:
		_conclude_game()
		return

	current_year += 1
	for nid: int in nations.keys():
		var nation: NationData = nations[nid]
		if not nation.is_collapsed:
			nation.policy_points += 1

	var new_era := _compute_era_for_year(current_year)
	if new_era != current_era:
		current_era = new_era
		narration_requested.emit(
			"시대 전환 (%d년 차)" % current_year,
			get_era_description(current_era),
			get_local_nation().archetype
		)

	year_changed.emit(current_year, current_era, get_era_title(current_era))
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_snapshot()


func _compute_era_for_year(yr: int) -> EraPhase:
	if yr <= 7:
		return EraPhase.ERA_1_PROSPERITY
	elif yr <= 14:
		return EraPhase.ERA_2_COMPETITION
	return EraPhase.ERA_3_CLIMAX


func get_era_title(era: EraPhase) -> String:
	match era:
		EraPhase.ERA_1_PROSPERITY:
			return "1단계: 번영기 (1~7년)"
		EraPhase.ERA_2_COMPETITION:
			return "2단계: 갈등·군비 경쟁 또는 협력기 (8~14년)"
		EraPhase.ERA_3_CLIMAX:
			return "3단계: 전면전·파멸 또는 평화 연합 완성 (15~21년)"
	return ""


func get_era_description(era: EraPhase) -> String:
	match era:
		EraPhase.ERA_1_PROSPERITY:
			return "각 나라가 기반을 다지는 시기입니다. 정책 포인트(PP)로 경제와 사회의 첫 방향을 결정하세요."
		EraPhase.ERA_2_COMPETITION:
			return "국경의 긴장이 높아지거나 공동 프로젝트가 꽃피는 시기입니다. 군비와 외교의 갈림길에 섰습니다!"
		EraPhase.ERA_3_CLIMAX:
			return "마지막 7년입니다! 대륙 평화 연합을 완성할 것인가, 끝없는 전쟁의 잿더미로 남을 것인가?"
	return ""


# =============================================================================
# 스킬트리 해금 & 경로 의존성 & 글로벌 기믹 발동
# =============================================================================

func try_unlock_skill(nation_id: int, skill_id: String) -> Dictionary:
	if not nations.has(nation_id) or not skill_catalog.has(skill_id):
		return {"ok": false, "reason": "잘못된 국가 또는 스킬 ID입니다."}

	var nation: NationData = nations[nation_id]
	var node: SkillNodeData = skill_catalog[skill_id]
	var check := nation.can_unlock_skill(node)
	if not check["ok"]:
		return check

	nation.apply_skill_unlock(node)
	skill_unlocked.emit(nation_id, skill_id)

	# [전략 병기] 해금 즉시 전 세계 환경오염으로 모든 국가 수입 50% 반감
	if node.triggers_global_pollution and not global_pollution_halved:
		global_pollution_halved = true
		global_crisis_triggered.emit(
			"strategic_weapon_pollution",
			"[전 지구적 재앙] %s이(가) '전략 병기'를 배치하여 심각한 환경오염이 발생했습니다! 이제부터 모든 국가의 자원 수입이 50%%로 반감됩니다!" % nation.nation_name
		)

	# [대륙 평화 연합] 생존 참여국 과반수 해금 시 전쟁 불가 평화 엔딩 달성
	if node.triggers_peace_union_vote:
		_check_peace_union_majority()

	return {"ok": true, "reason": "%s 해금 완료!" % node.title}


func _check_peace_union_majority() -> void:
	var alive_count := 0
	var union_count := 0
	for nid: int in nations.keys():
		var n: NationData = nations[nid]
		if not n.is_collapsed:
			alive_count += 1
			if n.has_skill("dip_peace_3"):
				union_count += 1

	if alive_count > 0 and union_count * 2 > alive_count:
		peace_union_achieved = true
		narration_requested.emit(
			"대륙 평화 연합 출범!",
			"생존 국가 과반수(%d/%d개국)가 [대륙 평화 연합]을 해금하여 모든 전쟁이 영구 종식되었습니다!" % [union_count, alive_count],
			ThemeProfile.Archetype.AGRI_WELFARE
		)
		_conclude_game()


# =============================================================================
# 4. 적극적 평화 액션 (평화도 바쁘고 재미있게!)
# =============================================================================

## 1) 공동 프로젝트 건설 ('평화의 다리', '국제 학교', '친환경 발전소')
func action_build_joint_project(
	actor_id: int,
	target_id: int,
	project_name: String = "평화의 다리"
) -> Dictionary:
	var validation := _validate_peace_diplomacy(actor_id, target_id, 80)
	if not validation["ok"]:
		return validation

	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if actor.at_war_with.has(target_id) or target.at_war_with.has(actor_id):
		return {"ok": false, "reason": "교전 중인 국가와는 무역·공동 프로젝트를 진행할 수 없습니다!"}
	if actor.is_at_war() or target.is_at_war():
		return {"ok": false, "reason": "전쟁 중인 국가는 국경 교역이 마비되어 공동 프로젝트를 건설할 수 없습니다! (먼저 휴전하세요)"}
	if actor.is_devastated_ruin or target.is_devastated_ruin:
		return {"ok": false, "reason": "초토화(폐허) 상태인 국가와는 공동 프로젝트를 지을 수 없습니다! 먼저 구호·복구하세요."}

	# 이웃당 최대 3종(평화의 다리 · 국제 학교 · 친환경 발전소 각 1개)으로 무한 중첩 방지
	var existing_list: Array = actor.joint_projects_by_neighbor.get(target_id, [])
	var all_projects: Array[String] = ["평화의 다리", "국제 학교", "친환경 발전소"]
	if existing_list.size() >= all_projects.size():
		return {
			"ok": false,
			"reason": "[%s] 국경에는 이미 3대 공동 프로젝트가 모두 완공되었습니다! 다른 이웃 나라와 협력해 보세요." % target.nation_name
		}
	var chosen_name := project_name
	if existing_list.has(chosen_name):
		for candidate: String in all_projects:
			if not existing_list.has(candidate):
				chosen_name = candidate
				break

	var cost := 80
	actor.gold -= cost
	actor.stat_peace_gold_invested += cost
	actor.stat_joint_projects_built += 1
	target.stat_joint_projects_built += 1

	if not actor.joint_projects_by_neighbor.has(target_id):
		actor.joint_projects_by_neighbor[target_id] = []
	(actor.joint_projects_by_neighbor[target_id] as Array).append(chosen_name)

	if not target.joint_projects_by_neighbor.has(actor_id):
		target.joint_projects_by_neighbor[actor_id] = []
	(target.joint_projects_by_neighbor[actor_id] as Array).append(chosen_name)

	# 양국 자원/행복 즉시 상승
	actor.real_happiness = clampf(actor.real_happiness + 8.0, 0.0, 100.0)
	target.real_happiness = clampf(target.real_happiness + 8.0, 0.0, 100.0)
	actor.population += 45
	target.population += 45
	total_peace_actions_count += 1

	var payload := {
		"type": "joint_project",
		"actor_id": actor_id,
		"target_id": target_id,
		"project_name": chosen_name,
		"message": "%s와(과) %s 국경에 [%s]가 완공되어 꽃길과 기차역이 열렸습니다! (%d/3)" % [
			actor.nation_name, target.nation_name, chosen_name, (actor.joint_projects_by_neighbor[target_id] as Array).size()
		]
	}
	peace_action_executed.emit(payload)
	return {"ok": true, "reason": payload["message"]}


## 2-B) 자국 전후 자력 복구 (폐허 상태일 때 교전이 멈췄으면 자력으로 복구 가능 — 소프트락 방지)
func action_self_reconstruct(actor_id: int) -> Dictionary:
	if not nations.has(actor_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	var actor: NationData = nations[actor_id]
	if actor.is_collapsed:
		return {"ok": false, "reason": "이미 멸망한 국가입니다."}
	if not actor.is_devastated_ruin:
		return {"ok": false, "reason": "우리 영토는 현재 폐허 상태가 아닙니다."}
	if actor.is_at_war():
		return {"ok": false, "reason": "교전 중에는 자력 복구를 진행할 수 없습니다! 먼저 평화 중재나 휴전을 맺으세요."}

	var cost := 60
	var emergency := false
	if actor.gold >= cost:
		actor.gold -= cost
		actor.stat_peace_gold_invested += cost
	else:
		# 예산이 부족해도 영구 소프트락되지 않도록 시민 비상 재건 허용 (보유 골드 소진 + 행복 -5%)
		emergency = true
		var paid := maxi(0, actor.gold)
		actor.gold = mini(actor.gold, 0)
		actor.stat_peace_gold_invested += paid
		actor.real_happiness = clampf(actor.real_happiness - 5.0, 0.0, 100.0)

	actor.is_devastated_ruin = false
	actor.population += 30
	actor._refresh_territory_state()
	total_peace_actions_count += 1

	var msg := (
		"[비상 전후 복구] %s 시민들이 허리띠를 졸라매고 스스로 폐허를 치워 생산을 재개했습니다! (예산 부족으로 행복 -5%%)" % actor.nation_name
		if emergency
		else "[전후 자력 복구] %s이(가) 60G를 투입해 폐허가 된 영토를 복구하고 정상 생산을 재개했습니다!" % actor.nation_name
	)
	var payload := {
		"type": "humanitarian_aid",
		"actor_id": actor_id,
		"target_id": actor_id,
		"restored_ruin": true,
		"message": msg
	}
	peace_action_executed.emit(payload)
	return {"ok": true, "reason": msg}


## 2) 인도적 구호 및 복구 (검게 탄 이웃의 폐허를 초록 땅으로 복구)
func action_send_humanitarian_aid(actor_id: int, target_id: int) -> Dictionary:
	var validation := _validate_peace_diplomacy(actor_id, target_id, 70)
	if not validation["ok"]:
		return validation

	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if target.naval_blockade_timer > 0.0:
		return {
			"ok": false,
			"reason": "[해군 해상 봉쇄 중] %s의 항구가 적 해군에 봉쇄되어 구호 물자가 진입할 수 없습니다! (남은 시간: %ds)" % [
				target.nation_name, int(ceil(target.naval_blockade_timer))
			]
		}
	var cost := 70
	actor.gold -= cost
	actor.stat_peace_gold_invested += cost

	var was_ruin := target.is_devastated_ruin
	target.is_devastated_ruin = false
	target.population += 80
	target.real_happiness = clampf(target.real_happiness + 12.0, 0.0, 100.0)
	target._refresh_territory_state()

	actor.real_happiness = clampf(actor.real_happiness + 6.0, 0.0, 100.0)
	if was_ruin:
		actor.stat_ruins_restored_by_aid += 1
	total_peace_actions_count += 1

	var msg := "%s이(가) %s에 구호 물자를 보내 검게 탄 폐허를 다시 푸른 초원으로 복구했습니다!" % [actor.nation_name, target.nation_name]
	var payload := {
		"type": "humanitarian_aid",
		"actor_id": actor_id,
		"target_id": target_id,
		"restored_ruin": was_ruin,
		"message": msg
	}
	peace_action_executed.emit(payload)
	return {"ok": true, "reason": msg}


## 3) 평화 중재 (교전 중인 두 나라 사이에 개입해 30초간 강제 휴전 발동)
func action_mediate_peace_truce(mediator_id: int, warring_a_id: int, warring_b_id: int) -> Dictionary:
	if not nations.has(mediator_id) or not nations.has(warring_a_id) or not nations.has(warring_b_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	if warring_a_id == warring_b_id:
		return {"ok": false, "reason": "서로 다른 두 교전 국가를 지정해야 합니다."}

	var mediator: NationData = nations[mediator_id]
	var nation_a: NationData = nations[warring_a_id]
	var nation_b: NationData = nations[warring_b_id]
	if mediator.is_collapsed or nation_a.is_collapsed or nation_b.is_collapsed:
		return {"ok": false, "reason": "멸망한 국가에는 평화 중재를 실행할 수 없습니다."}
	if not nation_a.at_war_with.has(warring_b_id) and not nation_b.at_war_with.has(warring_a_id):
		return {"ok": false, "reason": "선택한 두 국가는 현재 교전 중이 아닙니다."}
	if mediator.peace_diplomacy_lock_timer > 0.0:
		return {"ok": false, "reason": "정치적 선동 여파로 평화 외교가 잠겨 있습니다."}
	if mediator.gold < 60:
		return {"ok": false, "reason": "평화 중재 사절단 파견 예산(60 골드)이 부족합니다."}

	mediator.gold -= 60
	mediator.stat_peace_gold_invested += 60
	mediator.stat_mediations_performed += 1
	total_peace_actions_count += 1

	nation_a.forced_truce_timer = 30.0
	nation_b.forced_truce_timer = 30.0
	nation_a.at_war_with.erase(warring_b_id)
	nation_b.at_war_with.erase(warring_a_id)
	nation_a._refresh_territory_state()
	nation_b._refresh_territory_state()

	var msg := "%s의 평화 중재로 %s와(과) %s 사이에 30초간 강제 휴전이 발효되었습니다!" % [
		mediator.nation_name, nation_a.nation_name, nation_b.nation_name
	]
	var payload := {
		"type": "peace_mediation",
		"actor_id": mediator_id,
		"target_a_id": warring_a_id,
		"target_b_id": warring_b_id,
		"message": msg
	}
	peace_action_executed.emit(payload)
	return {"ok": true, "reason": msg}


## 4) 문화 축제 개최 (국경 너머 픽셀 불꽃놀이 -> 정치적 선동/불신 실시간 정화)
func action_hold_cultural_festival(actor_id: int, target_id: int) -> Dictionary:
	var validation := _validate_peace_diplomacy(actor_id, target_id, 50)
	if not validation["ok"]:
		return validation

	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	var cost := 50
	actor.gold -= cost
	actor.stat_peace_gold_invested += cost
	actor.stat_festivals_held += 1
	total_peace_actions_count += 1

	# 정치적 선동(불신) 및 복수심 정화
	actor.distrust_targets.erase(target_id)
	target.distrust_targets.erase(actor_id)
	actor.revenge_buff_targets.erase(target_id)
	target.revenge_buff_targets.erase(actor_id)
	target.peace_diplomacy_lock_timer = 0.0

	var bonus := 10.0 if actor.has_skill("dip_peace_1") else 6.0
	actor.real_happiness = clampf(actor.real_happiness + bonus, 0.0, 100.0)
	target.real_happiness = clampf(target.real_happiness + bonus, 0.0, 100.0)

	var msg := "%s와(과) %s 국경 밤하늘에 문화 축제 불꽃놀이가 피어올라 모든 불신과 선동이 정화되었습니다!" % [
		actor.nation_name, target.nation_name
	]
	var payload := {
		"type": "cultural_festival",
		"actor_id": actor_id,
		"target_id": target_id,
		"message": msg
	}
	peace_action_executed.emit(payload)
	return {"ok": true, "reason": msg}


## 정치적 선동 액션 ([언론 장악] 해금 시 사용 가능: 지지율/행복 임시 +20%, 3년간 평화 외교 잠금, 재사용 쿨타임 45초)
func action_political_agitation(actor_id: int, target_id: int) -> Dictionary:
	if not nations.has(actor_id) or not nations.has(target_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	if actor_id == target_id:
		return {"ok": false, "reason": "다른 국가를 적대 선동 대상으로 선택해 주세요."}
	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if actor.is_collapsed or target.is_collapsed:
		return {"ok": false, "reason": "멸망한 국가에는 정치적 선동을 실행할 수 없습니다."}
	if not actor.has_skill("pol_prop_1"):
		return {"ok": false, "reason": "[언론 장악] 정책을 먼저 해금해야 합니다."}
	if actor.agitation_cooldown_timer > 0.0:
		return {
			"ok": false,
			"reason": "[정치적 선동 대기] %d초 뒤에 다시 선동 방송을 송출할 수 있습니다." % int(ceil(actor.agitation_cooldown_timer))
		}

	actor.agitation_cooldown_timer = 45.0
	actor.real_happiness = clampf(actor.real_happiness + 20.0, 0.0, 100.0)
	# 3년간(현실 360초) 평화 외교 잠금
	actor.peace_diplomacy_lock_timer = REAL_SECONDS_PER_YEAR * 3.0
	if not actor.distrust_targets.has(target_id):
		actor.distrust_targets.append(target_id)
	if not target.distrust_targets.has(actor_id):
		target.distrust_targets.append(actor_id)

	narration_requested.emit(
		"정치적 선동 방송",
		"%s이(가) %s을(를) 향한 적대적 선동을 시작했습니다! 내부 결속은 임시로 올랐으나 3년간 평화 외교가 봉쇄됩니다." % [
			actor.nation_name, target.nation_name
		],
		ThemeProfile.Archetype.PROPAGANDA_REGIME
	)
	return {"ok": true, "reason": "정치적 선동 발동! (지지율 임시 +20%, 3년간 평화 외교 잠금)"}


func _validate_peace_diplomacy(actor_id: int, target_id: int, required_gold: int) -> Dictionary:
	if not nations.has(actor_id) or not nations.has(target_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	if actor_id == target_id:
		return {"ok": false, "reason": "이웃 국가를 대상으로 선택해 주세요."}
	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if actor.is_collapsed or target.is_collapsed:
		return {"ok": false, "reason": "멸망한 국가와는 외교 액션을 진행할 수 없습니다."}
	if actor.peace_diplomacy_lock_timer > 0.0:
		return {
			"ok": false,
			"reason": "[정치적 선동 부작용] 언론 장악 선동으로 인해 남은 %d초 동안 평화 외교가 잠겨 있습니다!" % int(ceil(actor.peace_diplomacy_lock_timer))
		}
	if actor.gold < required_gold:
		return {"ok": false, "reason": "예산(골드)이 부족합니다. (필요: %d 골드)" % required_gold}
	return {"ok": true, "reason": ""}


# =============================================================================
# 4-B. 역설적 전쟁 메커니즘 (영토 초토화 / 복수의 악순환 / 전쟁의 여파)
# =============================================================================

## 전투력 비교 및 예상 승패 계산 (HUD 예측 표시 & 실제 전투 판정 공용)
func evaluate_battle_forecast(attacker_id: int, defender_id: int, unit_type: String = "army") -> Dictionary:
	if not nations.has(attacker_id) or not nations.has(defender_id):
		return {"atk": 0.0, "def": 1.0, "ratio": 0.0, "outcome": "repelled", "label": "판정 불가"}
	var attacker: NationData = nations[attacker_id]
	var defender: NationData = nations[defender_id]
	var is_revenge := attacker.revenge_buff_targets.has(defender_id)
	var power_mult := 1.5 if is_revenge else 1.0

	var atk_score := 0.0
	var def_score := 1.0
	if unit_type == "army":
		atk_score = attacker.get_army_attack_power() * power_mult
		def_score = defender.get_army_defense_power()
	elif unit_type == "navy":
		atk_score = attacker.get_navy_combat_power() * power_mult
		def_score = maxf(4.0, defender.get_navy_combat_power() * 1.15 + float(defender.army_power) * 0.25)
	elif unit_type == "air_force":
		atk_score = attacker.get_air_combat_power() * power_mult
		def_score = maxf(4.0, defender.get_air_combat_power() * 1.20 + float(defender.army_power) * 0.15)

	var ratio := atk_score / maxf(1.0, def_score)
	var outcome := "repelled"
	var label := "열세(격퇴·역공 1구역 상실 위험!)"
	if ratio >= 1.25:
		outcome = "decisive"
		label = "우세(대승 · 2구역 점령)"
	elif ratio >= 0.80:
		outcome = "stalemate"
		label = "비등(소모전 · 1구역)"
	elif ratio < 0.55:
		label = "압도적 열세(참패·본토 역점령 위험!)"
	return {
		"atk": atk_score,
		"def": def_score,
		"ratio": ratio,
		"outcome": outcome,
		"label": label
	}


## 군사 작전 실행: unit_type = "army" | "navy" | "air_force"
func action_launch_military_strike(
	attacker_id: int,
	defender_id: int,
	unit_type: String = "army"
) -> Dictionary:
	if peace_union_achieved:
		return {"ok": false, "reason": "[대륙 평화 연합]이 출범하여 어떠한 전쟁도 일으킬 수 없습니다!"}
	if not nations.has(attacker_id) or not nations.has(defender_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	if attacker_id == defender_id:
		return {"ok": false, "reason": "자국 영토는 공격할 수 없습니다."}

	var attacker: NationData = nations[attacker_id]
	var defender: NationData = nations[defender_id]

	if attacker.is_collapsed or defender.is_collapsed:
		return {"ok": false, "reason": "이미 멸망한 국가입니다."}
	if attacker.forced_truce_timer > 0.0:
		return {
			"ok": false,
			"reason": "[평화 중재 효력] 강제 휴전 중이므로 %d초 동안 공격 버튼이 잠겨 있습니다!" % int(ceil(attacker.forced_truce_timer))
		}
	if attacker.attack_cooldown_timer > 0.0:
		return {
			"ok": false,
			"reason": "[전선 재정비 중] %d초 뒤에 다시 군사 작전을 실행할 수 있습니다." % int(ceil(attacker.attack_cooldown_timer))
		}
	if attacker.non_aggression_pacts.has(defender_id) or (attacker.has_skill("dip_peace_2") and defender.has_skill("dip_peace_2")):
		return {"ok": false, "reason": "[불가침 조약]이 체결된 국가와는 상호 공격이 불가능합니다."}

	# 지리, 테크, 최소 병력 조건 확인 (병력이 없으면 출격 불가!)
	var base_cost := 60
	if unit_type == "army":
		if not attacker.neighbor_ids.has(defender_id):
			return {"ok": false, "reason": "육군은 국경을 맞댄 인접국으로만 진격할 수 있습니다."}
		if attacker.army_power < 4:
			return {"ok": false, "reason": "진격할 육군 병력이 부족합니다! (+육군으로 최소 4 이상 편성하세요)"}
		base_cost = 60
	elif unit_type == "navy":
		if not attacker.is_coastal or not defender.is_coastal:
			return {"ok": false, "reason": "해군은 공격국과 대상국 모두 해안선을 보유해야 출격할 수 있습니다."}
		if attacker.navy_power < 4:
			return {"ok": false, "reason": "출격할 해군 함대가 없습니다! (+해군으로 최소 4 이상 건조하세요)"}
		base_cost = 85 if attacker.has_skill("mil_force_2") else 105
	elif unit_type == "air_force":
		if not attacker.has_skill("mil_force_2"):
			return {"ok": false, "reason": "공군 폭격을 위해서는 [2단계: 입체 작전] 해금이 필요합니다."}
		if attacker.air_force_power < 4:
			return {"ok": false, "reason": "출격할 공군 편대가 없습니다! (+공군으로 최소 4 이상 편성하세요)"}
		base_cost = 120

	# [중화학 공업] 육·해군 비용 20% 할인
	if attacker.has_skill("eco_war_1") and (unit_type == "army" or unit_type == "navy"):
		base_cost = int(round(float(base_cost) * 0.8))

	if attacker.gold < base_cost:
		return {"ok": false, "reason": "군사 작전 비용이 부족합니다. (필요: %d 골드)" % base_cost}

	# 전쟁 상태 돌입 및 테마별 전쟁 경고 UI 시그널 발송
	var is_new_war := not attacker.at_war_with.has(defender_id)
	if not attacker.at_war_with.has(defender_id):
		attacker.at_war_with.append(defender_id)
	if not defender.at_war_with.has(attacker_id):
		defender.at_war_with.append(attacker_id)

	# 전쟁 발발 시 양국 간 공동 프로젝트 붕괴
	if attacker.joint_projects_by_neighbor.has(defender_id):
		attacker.joint_projects_by_neighbor.erase(defender_id)
	if defender.joint_projects_by_neighbor.has(attacker_id):
		defender.joint_projects_by_neighbor.erase(attacker_id)

	if is_new_war:
		war_declared.emit(attacker_id, defender_id, defender.archetype)
		if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
			NetworkManager.broadcast_world_event("war_declared", {
				"attacker_id": attacker_id,
				"defender_id": defender_id
			})

	# 비용·쿨타임(8초) 및 통계 반영
	attacker.gold -= base_cost
	attacker.stat_military_gold_spent += base_cost
	attacker.attack_cooldown_timer = 8.0

	# [역설 2: 복수의 악순환] 공격받았던 국가가 반격 시 공격력 +50%, 단 아군 인구·행복 2배 급감
	var is_revenge_strike := attacker.revenge_buff_targets.has(defender_id)
	var power_mult := 1.5 if is_revenge_strike else 1.0
	var self_loss_mult := 2.0 if is_revenge_strike else 1.0

	# 실질 전투력 비교 (대승 / 교착 / 격퇴)
	var fc := evaluate_battle_forecast(attacker_id, defender_id, unit_type)
	var atk_score: float = float(fc["atk"])
	var def_score: float = float(fc["def"])
	var outcome: String = str(fc["outcome"])

	var attacker_pop_loss := 0
	var defender_pop_loss := 0
	var self_happiness_drop := 7.0 * self_loss_mult
	var conquered_cells := 0
	var counter_lost_cells := 0
	var counter_lost_blocks := 0
	var extra_defeat_gold_loss := 0
	var war_loot_gold := 0
	var annexed_capital := false
	var outcome_tag := ""

	if outcome == "repelled":
		# 🛡️ 공격 격퇴 + 방어국 즉각 역공(반격 점령)!
		var ratio: float = float(fc["ratio"])
		var gap := clampf(def_score / maxf(1.0, atk_score), 1.25, 3.0)
		var is_crushing := (ratio < 0.55)
		outcome_tag = "참패·역공" if is_crushing else "격퇴·역공"
		attacker_pop_loss = int(round(125.0 * gap * self_loss_mult))
		defender_pop_loss = 25
		self_happiness_drop = (22.0 if is_crushing else 15.0) * self_loss_mult
		extra_defeat_gold_loss = 45 if is_crushing else 25
		attacker.gold -= extra_defeat_gold_loss

		if unit_type == "army":
			var lost_army := maxi(5, int(round(float(attacker.army_power) * (0.60 if is_crushing else 0.45))))
			attacker.army_power = maxi(1, attacker.army_power - lost_army)
			defender.army_power = maxi(2, defender.army_power - 1)
		elif unit_type == "navy":
			var lost_navy := maxi(4, int(round(float(attacker.navy_power) * 0.55)))
			attacker.navy_power = maxi(0, attacker.navy_power - lost_navy)
			defender.navy_power = maxi(0, defender.navy_power - 1)
		elif unit_type == "air_force":
			attacker.stat_air_sorties += 1
			var lost_air := maxi(4, int(round(float(attacker.air_force_power) * 0.55)))
			attacker.air_force_power = maxi(0, attacker.air_force_power - lost_air)
			defender.air_force_power = maxi(0, defender.air_force_power - 1)

		# 방어국의 반격 역공: 공격국의 국경 영토와 도시 구역을 오히려 역점령!
		var can_counter_land := (unit_type == "army") or attacker.neighbor_ids.has(defender_id)
		var can_counter_sea := (unit_type == "navy") and attacker.is_coastal and defender.is_coastal
		if can_counter_land or can_counter_sea:
			var counter_cells_req := clampi(int(round(6.0 * gap)), 6, 18)
			var counter_blocks_req := 2 if is_crushing else 1
			counter_lost_cells = _conquer_territory_cells(defender_id, attacker_id, counter_cells_req, can_counter_sea and not can_counter_land)
			counter_lost_blocks = _capture_city_blocks(defender_id, attacker_id, counter_blocks_req)
		else:
			# 공군 격추 반격: 아군 방공·기반시설 타격으로 도시 1구역 무력화
			counter_lost_blocks = _capture_city_blocks(defender_id, attacker_id, 1)

		# 압도적 열세 참패 또는 도시 3구역 이상 상실 시 공격국 본토가 폐허화!
		if is_crushing or attacker.get_lost_city_blocks_count() >= 3:
			attacker.is_devastated_ruin = true

		# 역공으로 공격국 시청(0번 블록)이 함락되거나 영토가 8셀 이하가 되면 공격국이 오히려 합병·멸망!
		var attacker_hall_fallen := (not attacker.city_blocks_owner.is_empty() and attacker.city_blocks_owner[0] == defender_id)
		if (attacker.territory_cells.size() <= 8 or attacker_hall_fallen) and not attacker.is_collapsed:
			var rem_att_cells := attacker.territory_cells.size()
			_conquer_territory_cells(defender_id, attacker_id, rem_att_cells + 5, false)
			for b_idx in range(attacker.city_blocks_owner.size()):
				attacker.city_blocks_owner[b_idx] = defender_id
			counter_lost_cells += rem_att_cells
			attacker.at_war_with.erase(defender_id)
			defender.at_war_with.erase(attacker_id)
			attacker.occupied_by_nation_id = defender_id
			attacker.trigger_collapse("무리한 침공이 %s에게 역공당해 수도와 시청을 빼앗기고 완전 합병되었습니다!" % defender.nation_name)
			_cleanup_collapsed_nation_ties(attacker.nation_id)
			_emit_nation_collapsed(attacker)
	else:
		# 🏆 대승(decisive) vs ⚔️ 교착/소승(stalemate)
		var is_decisive := (outcome == "decisive")
		outcome_tag = "대승" if is_decisive else "교착 소승"
		var block_take := 2 if is_decisive else 1
		attacker_pop_loss = int(round((35.0 if is_decisive else 65.0) * self_loss_mult))
		defender_pop_loss = int(round((105.0 if is_decisive else 80.0) * power_mult))

		if unit_type == "army":
			var cap_cells := clampi(10 + int((atk_score - def_score) * 0.55), 8, 22) if is_decisive else clampi(6 + int(atk_score * 0.15), 5, 11)
			conquered_cells = _conquer_territory_cells(attacker_id, defender_id, cap_cells, false)
			_capture_city_blocks(attacker_id, defender_id, block_take)
			# 약탈금은 항상 작전 비용(60G)보다 낮게 제한 -> 공격 연타 돈 복사 방지!
			war_loot_gold = (28 + mini(22, conquered_cells)) if is_decisive else (14 + mini(12, conquered_cells))
			attacker.army_power = maxi(2, attacker.army_power - (2 if is_decisive else 3))
			defender.army_power = maxi(2, defender.army_power - (5 if is_decisive else 3))
			if is_decisive:
				attacker.war_reparations_income = mini(20, attacker.war_reparations_income + 5)
				defender.war_reparations_debt = mini(20, defender.war_reparations_debt + 5)
		elif unit_type == "navy":
			attacker.stat_bombings_dealt += 1
			defender.naval_blockade_timer = 25.0 if is_decisive else 15.0
			var raided := mini(maxi(20, defender.gold / 5), 55 if is_decisive else 35)
			defender.gold = maxi(-200, defender.gold - raided)
			war_loot_gold = raided + (10 if is_decisive else 0)
			var naval_capture := clampi(8 + int(attacker.navy_power / 2), 6, 16) if is_decisive else clampi(4 + int(attacker.navy_power / 3), 4, 8)
			conquered_cells = _conquer_territory_cells(attacker_id, defender_id, naval_capture, true)
			_capture_city_blocks(attacker_id, defender_id, block_take)
			attacker.navy_power = maxi(0, attacker.navy_power - (1 if is_decisive else 2))
			defender.navy_power = maxi(0, defender.navy_power - (3 if is_decisive else 2))
			defender.army_power = maxi(2, defender.army_power - (2 if is_decisive else 1))
			if is_decisive:
				attacker.war_reparations_income = mini(20, attacker.war_reparations_income + 5)
				defender.war_reparations_debt = mini(20, defender.war_reparations_debt + 5)
		elif unit_type == "air_force":
			attacker.stat_air_sorties += 1
			attacker.stat_bombings_dealt += 1
			defender_pop_loss = int(round((150.0 if is_decisive else 105.0) * power_mult))
			var air_blocks := 2 if (is_decisive and attacker.has_skill("mil_force_3")) else 1
			_capture_city_blocks(attacker_id, defender_id, air_blocks)
			war_loot_gold = 20 if is_decisive else 10
			attacker.air_force_power = maxi(0, attacker.air_force_power - (1 if is_decisive else 2))
			defender.air_force_power = maxi(0, defender.air_force_power - 2)
			defender.army_power = maxi(2, defender.army_power - (4 if is_decisive else 2))

		attacker.gold += war_loot_gold
		attacker.war_loot_streak += 1

		# 방어국 영토가 8셀 이하로 줄어들거나 도시 0번(시청) 블록까지 함락되면 완전 점령(합병)!
		var city_hall_captured := (not defender.city_blocks_owner.is_empty() and defender.city_blocks_owner[0] == attacker_id)
		if (defender.territory_cells.size() <= 8 or city_hall_captured) and not defender.is_collapsed:
			var remain_cells := defender.territory_cells.size()
			_conquer_territory_cells(attacker_id, defender_id, remain_cells + 5, false)
			for b_idx in range(defender.city_blocks_owner.size()):
				defender.city_blocks_owner[b_idx] = attacker_id
			conquered_cells += remain_cells
			annexed_capital = true
			attacker.gold += 90
			war_loot_gold += 90
			attacker.at_war_with.erase(defender_id)
			defender.at_war_with.erase(attacker_id)
			# 합병된 국가의 배상금은 더 이상 별도 수입으로 무한 누적되지 않음 (점령지 통치로 전환)
			attacker.war_reparations_income = maxi(0, attacker.war_reparations_income - defender.war_reparations_debt)
			defender.war_reparations_debt = 0
			defender.occupied_by_nation_id = attacker_id
			defender.trigger_collapse("%s에게 도시 시청과 수도를 점령당해 국가가 완전 합병되었습니다! (전리품 +90G)" % attacker.nation_name)
			_cleanup_collapsed_nation_ties(defender.nation_id)
			_emit_nation_collapsed(defender)

		# [역설 1: 영토 초토화] 공군 폭격이거나 도시 3구역 이상 함락 시 방어국 영토가 '폐허'화
		if unit_type == "air_force" or defender.get_lost_city_blocks_count() >= 3:
			defender.is_devastated_ruin = true

	if is_revenge_strike:
		# 복수 반격 시에는 자국 역시 심각한 초토화 피해를 입음
		attacker.is_devastated_ruin = true

	# 인구 및 전사자 반영
	attacker.population = maxi(0, attacker.population - attacker_pop_loss)
	defender.population = maxi(0, defender.population - defender_pop_loss)
	attacker.stat_casualties += attacker_pop_loss + defender_pop_loss
	defender.stat_casualties += defender_pop_loss

	if not attacker.has_skill("pol_prop_2"):
		attacker.real_happiness = clampf(attacker.real_happiness - self_happiness_drop, 0.0, 100.0)
	if not defender.has_skill("pol_prop_2"):
		defender.real_happiness = clampf(defender.real_happiness - (5.0 if outcome == "repelled" else 11.0), 0.0, 100.0)

	# 공격받은 국가는 '복수의 악순환' 버프(반격 시 공격력 +50%, 피해 2배) 획득
	if not defender.revenge_buff_targets.has(attacker_id):
		defender.revenge_buff_targets.append(attacker_id)

	attacker._refresh_territory_state()
	defender._refresh_territory_state()

	# 멸망 판정
	if defender.population <= 0 and not defender.is_collapsed:
		defender.trigger_collapse("%s의 무차별 공격으로 영토가 잿더미가 되고 인구가 소멸했습니다." % attacker.nation_name)
		_cleanup_collapsed_nation_ties(defender.nation_id)
		_emit_nation_collapsed(defender)
	if attacker.population <= 0 and not attacker.is_collapsed:
		attacker.trigger_collapse("무리한 침공과 복수의 악순환으로 자국 인구가 모두 소진되었습니다.")
		_cleanup_collapsed_nation_ties(attacker.nation_id)
		_emit_nation_collapsed(attacker)

	total_battles_count += 1
	_check_war_aftermath_climate_crisis()

	var annex_note := " [수도 완전 합병!]" if annexed_capital else ""
	var blockade_note := " [항구 봉쇄!]" if (unit_type == "navy" and outcome != "repelled") else ""
	var summary_msg := ""
	if outcome == "repelled":
		var ruin_warn := " · 본토 폐허화!" if attacker.is_devastated_ruin else ""
		summary_msg = "💥 [%s!] %s(공격 %d)이(가) %s(방어 %d)의 역공에 참패! 아군 -%d명 · 군수손실 -%dG · 영토 %d셀 & 도시 %d구역 역점령당함%s" % [
			outcome_tag,
			attacker.nation_name,
			int(round(atk_score)),
			defender.nation_name,
			int(round(def_score)),
			attacker_pop_loss,
			base_cost + extra_defeat_gold_loss,
			counter_lost_cells,
			counter_lost_blocks,
			ruin_warn
		]
	else:
		summary_msg = "⚔️ [%s] %s의 %s(%d vs %d)! %s 영토 %d구역 점령 · 전리품 +%dG (비용 %dG)%s%s" % [
			outcome_tag,
			attacker.nation_name,
			_unit_korean_name(unit_type),
			int(round(atk_score)),
			int(round(def_score)),
			defender.nation_name,
			conquered_cells,
			war_loot_gold,
			base_cost,
			blockade_note,
			annex_note
		]

	var battle_payload := {
		"attacker_id": attacker_id,
		"defender_id": defender_id,
		"unit_type": unit_type,
		"outcome": outcome,
		"is_revenge": is_revenge_strike,
		"conquered_cells": conquered_cells,
		"war_loot_gold": war_loot_gold,
		"attacker_losses": attacker_pop_loss,
		"defender_losses": defender_pop_loss,
		"message": summary_msg
	}
	battle_occurred.emit(battle_payload)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_event("battle", battle_payload)
	return {"ok": true, "reason": summary_msg}


## 멸망·합병된 국가와 연결된 모든 공동 프로젝트·교역로·조약·교전 관계를 전 대륙에서 깔끔하게 정리
func _emit_nation_collapsed(n: NationData) -> void:
	nation_collapsed.emit(n.nation_id, n.archetype, n.collapse_reason)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_world_event("nation_collapsed", {
			"nation_id": n.nation_id,
			"reason": n.collapse_reason
		})


func _cleanup_collapsed_nation_ties(collapsed_id: int) -> void:
	if nations.has(collapsed_id):
		var c: NationData = nations[collapsed_id]
		c.joint_projects_by_neighbor.clear()
		c.non_aggression_pacts.clear()
		c.at_war_with.clear()
	for nid: int in nations.keys():
		if nid == collapsed_id:
			continue
		var other: NationData = nations[nid]
		other.joint_projects_by_neighbor.erase(collapsed_id)
		other.non_aggression_pacts.erase(collapsed_id)
		other.at_war_with.erase(collapsed_id)


## 실제 대륙 맵 그리드(owner_grid)에서 방어국 영토 셀을 공격국으로 이전(점령)하고 인접 그래프를 갱신
func _conquer_territory_cells(attacker_id: int, defender_id: int, max_cells: int, coastal_landing: bool) -> int:
	if map_data.is_empty() or max_cells <= 0:
		return 0
	var owner_grid: Array = map_data.get("owner_grid", [])
	var terrain_grid: Array = map_data.get("terrain_grid", [])
	if owner_grid.is_empty():
		return 0

	var attacker: NationData = nations[attacker_id]
	var defender: NationData = nations[defender_id]
	var candidates: Array[Dictionary] = []
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for cell: Vector2i in defender.territory_cells:
		var score := 1000.0 - cell.distance_to(attacker.capital_position / float(MapGenerator.CELL_PIXEL_SIZE))
		var touches_attacker := false
		var touches_water := false
		for d: Vector2i in dirs:
			var nx := cell.x + d.x
			var ny := cell.y + d.y
			if nx < 0 or nx >= MapGenerator.GRID_WIDTH or ny < 0 or ny >= MapGenerator.GRID_HEIGHT:
				continue
			if terrain_grid[ny][nx] != MapGenerator.TerrainType.LAND:
				touches_water = true
			elif int(owner_grid[ny][nx]) == attacker_id:
				touches_attacker = true
		if touches_attacker:
			score += 500.0
		if coastal_landing and touches_water:
			score += 650.0
		candidates.append({"cell": cell, "score": score})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)

	var taken := 0
	for item: Dictionary in candidates:
		if taken >= max_cells:
			break
		var c: Vector2i = item["cell"]
		owner_grid[c.y][c.x] = attacker_id
		defender.territory_cells.erase(c)
		attacker.territory_cells.append(c)
		attacker.occupied_cells_count += 1
		taken += 1

	# 인접국 & 해안선 여부 재계산
	if taken > 0:
		_territory_revision += 1
		_rebuild_neighbor_graph_from_grid()
	return taken


func _rebuild_neighbor_graph_from_grid() -> void:
	var owner_grid: Array = map_data.get("owner_grid", [])
	var terrain_grid: Array = map_data.get("terrain_grid", [])
	if owner_grid.is_empty():
		return
	for nid: int in nations.keys():
		var n: NationData = nations[nid]
		n.neighbor_ids.clear()
		n.is_coastal = false

	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for y in range(MapGenerator.GRID_HEIGHT):
		for x in range(MapGenerator.GRID_WIDTH):
			var oid: int = owner_grid[y][x]
			if oid < 0 or not nations.has(oid):
				continue
			var nation: NationData = nations[oid]
			for d: Vector2i in dirs:
				var nx := x + d.x
				var ny := y + d.y
				if nx < 0 or nx >= MapGenerator.GRID_WIDTH or ny < 0 or ny >= MapGenerator.GRID_HEIGHT:
					continue
				if terrain_grid[ny][nx] != MapGenerator.TerrainType.LAND:
					nation.is_coastal = true
				else:
					var other_id: int = owner_grid[ny][nx]
					if other_id >= 0 and other_id != oid and not nation.neighbor_ids.has(other_id):
						nation.neighbor_ids.append(other_id)


## 보유 병력 규모에 따른 점증적 편성 비용 계산 (후반 무한 양산 방지)
func get_recruit_cost(n: NationData, unit_type: String) -> int:
	var cost := 50
	if unit_type == "army":
		cost = 50 + maxi(0, n.army_power - 10) * 2
	elif unit_type == "navy":
		cost = 65 + n.navy_power * 4
	elif unit_type == "air_force":
		cost = 95 + n.air_force_power * 5
	if n.has_skill("eco_war_1") and (unit_type == "army" or unit_type == "navy"):
		cost = int(round(float(cost) * 0.8))
	return cost


## 육군/해군/공군 병력 증강 (해군력 보유 시 해상 교역 호위 & 상륙 점령력 강화)
func action_recruit_military(nation_id: int, unit_type: String) -> Dictionary:
	if not nations.has(nation_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	var n: NationData = nations[nation_id]
	if n.is_collapsed:
		return {"ok": false, "reason": "멸망한 국가입니다."}

	var pop_cost := 30
	if unit_type == "navy":
		if not n.is_coastal:
			return {"ok": false, "reason": "내륙 국가는 해군 함대를 건조할 수 없습니다."}
		pop_cost = 25
	elif unit_type == "air_force":
		if not n.has_skill("mil_force_2"):
			return {"ok": false, "reason": "공군 편성을 위해서는 [2단계: 입체 작전] 해금이 필요합니다."}
		pop_cost = 20

	var cost := get_recruit_cost(n, unit_type)

	if n.gold < cost:
		return {"ok": false, "reason": "병력 증강 예산이 부족합니다. (필요: %dG)" % cost}
	if n.population <= pop_cost + 50:
		return {"ok": false, "reason": "징집할 인구가 부족합니다."}

	n.gold -= cost
	n.population -= pop_cost
	n.stat_military_gold_spent += cost
	if unit_type == "army":
		n.army_power += 5
	elif unit_type == "navy":
		n.navy_power += 4
	elif unit_type == "air_force":
		n.air_force_power += 4

	var label := "육군 +5" if unit_type == "army" else ("해군 함대 +4 (해상 호위·상륙 강화)" if unit_type == "navy" else "공군 편대 +4")
	return {"ok": true, "reason": "%s 증강 완료! (매 틱 군비 유지비가 증가합니다)" % label}


## 상대국 도시의 9개 블록 중 외곽 블록(8->1번)부터 시청(0번) 순서로 점령
func _capture_city_blocks(attacker_id: int, defender_id: int, count: int) -> int:
	if not nations.has(defender_id):
		return 0
	var defender: NationData = nations[defender_id]
	if defender.city_blocks_owner.size() < 9:
		defender.city_blocks_owner.clear()
		for _i in range(9):
			defender.city_blocks_owner.append(defender_id)

	var captured := 0
	# 외곽 블록(8..1) 먼저 점령 후, 마지막에 0번(시청) 점령
	var order: Array[int] = [8, 7, 6, 5, 4, 3, 2, 1, 0]
	for b_idx: int in order:
		if captured >= count:
			break
		if defender.city_blocks_owner[b_idx] != attacker_id:
			defender.city_blocks_owner[b_idx] = attacker_id
			captured += 1
	return captured


## 특정 대상국(target_id)에 대해 내가 실제로 점령한 도시 블록이 있어 통치 정책을 실행할 수 있는지 확인
func can_use_occupation_policy(actor_id: int, target_id: int) -> bool:
	if actor_id == target_id or not nations.has(actor_id) or not nations.has(target_id):
		return false
	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if actor.is_collapsed:
		return false
	return target.get_blocks_occupied_by(actor_id) > 0 or target.occupied_by_nation_id == actor_id


## 내가 현재 점령(부분 또는 완전 합병) 중인 첫 번째 타국 ID 반환 (없으면 -1)
func get_first_occupied_target_id(actor_id: int) -> int:
	for nid: int in nations.keys():
		if can_use_occupation_policy(actor_id, nid):
			return nid
	return -1


## 점령지 3대 통치 선택지 ("exploit" 강제 수탈 / "garrison" 군사 기지화 / "liberate" 평화 자치 반환)
func action_occupation_policy(actor_id: int, target_id: int, policy_type: String) -> Dictionary:
	if not nations.has(actor_id) or not nations.has(target_id):
		return {"ok": false, "reason": "유효하지 않은 국가입니다."}
	if actor_id == target_id:
		return {"ok": false, "reason": "자국에는 점령지 통치 정책을 사용할 수 없습니다."}

	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	if actor.is_collapsed:
		return {"ok": false, "reason": "멸망한 국가입니다."}

	# 반드시 현재 대상국(target)의 도시 블록을 내가 직접 점령 중일 때만 허용!
	var my_blocks := target.get_blocks_occupied_by(actor_id)
	if my_blocks <= 0 and target.occupied_by_nation_id != actor_id:
		return {
			"ok": false,
			"reason": "[%s]의 영토·도시 구역을 먼저 전쟁으로 점령해야 점령 통치 정책을 실행할 수 있습니다!" % target.nation_name
		}

	match policy_type:
		"exploit":
			# 1. 강제 수탈: 15초 쿨타임 + 반복 수탈 시 체감 감소 & 저항군 반란 해방!
			if actor.exploit_cooldowns.has(target_id):
				var rem_sec := int(ceil(float(actor.exploit_cooldowns[target_id])))
				return {"ok": false, "reason": "[강제 수탈 대기] %s 점령지에서 %d초 뒤에 다시 징수할 수 있습니다." % [target.nation_name, rem_sec]}

			var base_loot := 75 + my_blocks * 20
			var diminish := maxf(0.25, 1.0 - float(actor.resistance_unrest) * 0.20)
			var loot := maxi(25, int(round(float(base_loot) * diminish)))
			actor.gold += loot
			actor.exploit_cooldowns[target_id] = 15.0
			target.gold = maxi(-200, target.gold - loot / 2)
			target.is_devastated_ruin = true
			actor.resistance_unrest += 1
			actor.real_happiness = clampf(actor.real_happiness - 7.0, 0.0, 100.0)

			var rebellion_note := ""
			if actor.resistance_unrest >= 4:
				# 저항군 무장 봉기: 점령 도시 1구역 자력 해방 + 주둔 육군 피해!
				var freed_block := false
				for b_idx in range(target.city_blocks_owner.size()):
					if target.city_blocks_owner[b_idx] == actor_id and b_idx != 0:
						target.city_blocks_owner[b_idx] = target_id
						freed_block = true
						break
				if freed_block and target.occupied_by_nation_id == actor_id:
					target.occupied_by_nation_id = -1
					target.is_collapsed = false
					target.collapse_reason = ""
					target.independence_progress = 0
					target.resistance_cooldown_timer = 0.0
					target.population = maxi(target.population, 320)
					_restore_liberated_cells(actor_id, target_id, 10)
					actor.occupied_cells_count = maxi(0, actor.occupied_cells_count - 10)
				actor.army_power = maxi(2, actor.army_power - 4)
				actor.resistance_unrest = maxi(1, actor.resistance_unrest - 2)
				rebellion_note = " ⚠️ [저항군 대반란!] 1구역이 해방되고 주둔 육군 -4 손실!"

			target._refresh_territory_state()
			actor._refresh_territory_state()
			var msg := "[강제 수탈] %s 점령지(%d구역)에서 +%dG 징수 (수탈 효율 %d%%)%s" % [
				target.nation_name, my_blocks, loot, int(round(diminish * 100.0)), rebellion_note
			]
			narration_requested.emit("점령지 통치 보고", msg, actor.archetype)
			return {"ok": true, "reason": msg}

		"garrison":
			# 2. 군사 기지화: 점령지에 전초기지를 세워 육군력 +6 & 도시 블록 1곳 추가 장악, 단 유지비 급증!
			if actor.gold < 55:
				return {"ok": false, "reason": "점령지 군사 기지화 예산(55G)이 부족합니다."}
			actor.gold -= 55
			actor.stat_military_gold_spent += 55
			actor.army_power += 6
			actor.occupation_garrison_level += 1
			_capture_city_blocks(actor_id, target_id, 1)
			var msg_g := "[점령지 군사 기지화] %s 점령 구역에 전초기지를 세워 육군 +6 증가! (단, 점령 유지비가 급증해 전쟁을 멈추면 적자가 납니다)" % target.nation_name
			narration_requested.emit("점령지 기지화 완료", msg_g, actor.archetype)
			return {"ok": true, "reason": msg_g}

		"liberate":
			# 3. 평화 자치 반환: 점령한 블록과 영토를 돌려주고 독립·평화 재건 협정 체결
			for i in range(target.city_blocks_owner.size()):
				if target.city_blocks_owner[i] == actor_id:
					target.city_blocks_owner[i] = target_id
			var restored_cells := 0
			if target.occupied_by_nation_id == actor_id:
				target.occupied_by_nation_id = -1
				target.is_collapsed = false
				target.collapse_reason = ""
				target.independence_progress = 0
				target.resistance_cooldown_timer = 0.0
				target.population = maxi(target.population, 450)
				target.gold = maxi(target.gold, 120)
				restored_cells = _restore_liberated_cells(actor_id, target_id, 35)
			else:
				restored_cells = _restore_liberated_cells(actor_id, target_id, 15)
			actor.occupied_cells_count = maxi(0, actor.occupied_cells_count - restored_cells)
			actor.resistance_unrest = 0
			actor.occupation_garrison_level = maxi(0, actor.occupation_garrison_level - 1)
			actor.war_reparations_income = maxi(0, actor.war_reparations_income - target.war_reparations_debt)
			target.war_reparations_debt = 0
			actor.at_war_with.erase(target_id)
			target.at_war_with.erase(actor_id)
			target.is_devastated_ruin = false
			actor.real_happiness = clampf(actor.real_happiness + 14.0, 0.0, 100.0)
			target.real_happiness = clampf(target.real_happiness + 16.0, 0.0, 100.0)
			actor.stat_ruins_restored_by_aid += 1
			total_peace_actions_count += 1
			actor._refresh_territory_state()
			target._refresh_territory_state()
			var msg_l := "[평화 자치 반환] %s의 점령 구역을 반환하고 평화 재건 협정을 맺었습니다! 저항군이 해산되고 양국 행복도가 크게 상승합니다!" % target.nation_name
			peace_action_executed.emit({
				"type": "liberate_occupation",
				"actor_id": actor_id,
				"target_id": target_id,
				"message": msg_l
			})
			return {"ok": true, "reason": msg_l}

	return {"ok": false, "reason": "알 수 없는 점령 정책입니다."}


## 멸망·피점령 국가 전용: 지하 저항군 결집 (3회 결집 시 독립 봉기로 국가 재건!)
func action_underground_resistance(actor_id: int) -> Dictionary:
	if not nations.has(actor_id):
		return {"ok": false, "reason": "국가 정보를 찾을 수 없습니다."}
	var actor: NationData = nations[actor_id]
	if not actor.is_collapsed:
		return {"ok": false, "reason": "멸망 또는 피점령 상태에서만 지하 저항군을 결집할 수 있습니다."}
	if actor.resistance_cooldown_timer > 0.0:
		return {
			"ok": false,
			"reason": "[지하 연락망 재정비 중] %d초 뒤에 다시 저항군을 결집할 수 있습니다." % int(ceil(actor.resistance_cooldown_timer))
		}

	actor.resistance_cooldown_timer = 10.0
	actor.independence_progress = mini(100, actor.independence_progress + 34)

	var occ_id: int = actor.occupied_by_nation_id
	if occ_id >= 0 and nations.has(occ_id):
		var occ: NationData = nations[occ_id]
		if not occ.is_collapsed:
			occ.resistance_unrest += 1

	if actor.independence_progress >= 100:
		actor.independence_progress = 0
		actor.resistance_cooldown_timer = 0.0
		actor.is_collapsed = false
		actor.collapse_reason = ""
		actor.is_devastated_ruin = false
		actor.population = maxi(actor.population, 420)
		actor.gold = maxi(actor.gold, 150)
		actor.real_happiness = maxf(actor.real_happiness, 55.0)
		actor.army_power = maxi(actor.army_power, 6)
		actor.forced_truce_timer = 20.0

		if actor.city_blocks_owner.size() > 0:
			actor.city_blocks_owner[0] = actor_id
		if occ_id >= 0 and nations.has(occ_id):
			var occupier: NationData = nations[occ_id]
			var freed := 0
			for b_idx in range(actor.city_blocks_owner.size()):
				if actor.city_blocks_owner[b_idx] == occ_id:
					actor.city_blocks_owner[b_idx] = actor_id
					freed += 1
					if freed >= 3:
						break
			var restored := _restore_liberated_cells(occ_id, actor_id, 20)
			occupier.occupied_cells_count = maxi(0, occupier.occupied_cells_count - restored)
			actor.at_war_with.erase(occ_id)
			occupier.at_war_with.erase(actor_id)
			occupier._refresh_territory_state()

		actor.occupied_by_nation_id = -1
		actor._refresh_territory_state()
		_territory_revision += 1

		var msg_ind := "✊ [독립 만세!] %s의 지하 저항군이 마침내 독립을 쟁취하여 국가를 재건했습니다! (20초 보호 휴전)" % actor.nation_name
		narration_requested.emit("독립 봉기 성공", msg_ind, actor.archetype)
		return {"ok": true, "reason": msg_ind}

	var msg_prog := "✊ [지하 저항군 결집] %s에서 비밀 독립운동이 확산되고 있습니다! (독립 게이지 %d%%)" % [
		actor.nation_name, actor.independence_progress
	]
	narration_requested.emit("지하 저항군 활동", msg_prog, actor.archetype)
	return {"ok": true, "reason": msg_prog}


## 평화 자치 반환 시 점령국(actor_id)이 차지했던 피점령국(target_id) 수도 주변 셀들을 원래 국가로 반환
func _restore_liberated_cells(actor_id: int, target_id: int, restore_count: int) -> int:
	if map_data.is_empty():
		return 0
	var owner_grid: Array = map_data.get("owner_grid", [])
	if owner_grid.is_empty():
		return 0
	var actor: NationData = nations[actor_id]
	var target: NationData = nations[target_id]
	var cap_cell := target.capital_position / float(MapGenerator.CELL_PIXEL_SIZE)
	var cands: Array[Dictionary] = []
	for cell: Vector2i in actor.territory_cells:
		cands.append({"cell": cell, "d": Vector2(cell.x, cell.y).distance_squared_to(cap_cell)})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))

	var restored := 0
	for item: Dictionary in cands:
		if restored >= restore_count or actor.territory_cells.size() <= 12:
			break
		var c: Vector2i = item["cell"]
		owner_grid[c.y][c.x] = target_id
		actor.territory_cells.erase(c)
		target.territory_cells.append(c)
		restored += 1
	if restored > 0:
		_territory_revision += 1
		_rebuild_neighbor_graph_from_grid()
	return restored


## [역설 3: 전쟁의 여파] 누적 전투 횟수가 참여국 수 비례 임계치를 넘으면 기후 재앙/난민 발동
func _check_war_aftermath_climate_crisis() -> void:
	if climate_refugee_crisis_active:
		return
	var threshold := maxi(6, int(ceil(float(participant_count) * 1.5)))
	if total_battles_count >= threshold:
		climate_refugee_crisis_active = true
		global_crisis_triggered.emit(
			"climate_refugee_crisis",
			"[전쟁의 여파: 기후 재앙 & 난민 위기] 대륙의 누적 전투(%d회)가 임계점을 넘어 검은 재가 하늘을 뒤덮었습니다! 전쟁에 참여하지 않은 중립국까지 실시간으로 자원과 행복도가 감소합니다!" % total_battles_count
		)


func _unit_korean_name(unit_type: String) -> String:
	match unit_type:
		"army":
			return "육군 진격"
		"navy":
			return "해군 봉쇄 포격"
		"air_force":
			return "공군 초토화 폭격"
	return "군사 작전"


# =============================================================================
# 5. 엔딩 분기: <잿빛 왕관 — 전쟁의 영수증> vs <푸른 왕관 — 평화의 영수증>
# =============================================================================

func force_conclude_for_teacher() -> Dictionary:
	return _conclude_game()


func _conclude_game() -> Dictionary:
	is_match_running = false

	# 학급 전체 누적 통계 집계
	var sum_air_sorties := 0
	var sum_bombings := 0
	var sum_casualties := 0
	var sum_military_gold := 0
	var sum_peace_gold := 0
	var sum_joint_projects := 0
	var sum_ruins_restored := 0
	var sum_surviving_pop := 0
	var sum_initial_pop := 0
	var collapsed_nations_count := 0
	var ruined_nations_count := 0

	var top_nation: NationData = get_local_nation()
	var top_score := -999999

	for nid: int in nations.keys():
		var n: NationData = nations[nid]
		sum_air_sorties += n.stat_air_sorties
		sum_bombings += n.stat_bombings_dealt
		sum_casualties += n.stat_casualties
		sum_military_gold += n.stat_military_gold_spent
		sum_peace_gold += n.stat_peace_gold_invested
		sum_joint_projects += n.stat_joint_projects_built
		sum_ruins_restored += n.stat_ruins_restored_by_aid
		sum_surviving_pop += n.population
		sum_initial_pop += n.initial_population
		if n.is_collapsed:
			collapsed_nations_count += 1
		if n.is_devastated_ruin:
			ruined_nations_count += 1

		var score := n.population + n.gold * 2 + int(n.real_happiness * 10.0)
		if not n.is_collapsed and score > top_score:
			top_score = score
			top_nation = n

	# 공동 프로젝트는 양국에 각각 기록되므로 2로 나눔
	sum_joint_projects = int(ceil(float(sum_joint_projects) * 0.5))

	# 엔딩 판정:
	# - 평화 연합 달성 OR (전투 비율이 낮고 기후 재앙/전략 병기가 없으며 평화 액션이 우세할 때) -> <푸른 왕관>
	# - 그 외 전쟁이 지배한 경우 -> <잿빛 왕관>
	var war_ratio := float(total_battles_count) / float(maxi(1, total_battles_count + total_peace_actions_count))
	var is_peace_ending := false
	if peace_union_achieved:
		is_peace_ending = true
	elif not global_pollution_halved and not climate_refugee_crisis_active and war_ratio < 0.35 and collapsed_nations_count == 0:
		is_peace_ending = true

	var local_nation := get_local_nation()
	var unlocked_titles: Array[String] = []
	for sid: String in local_nation.unlocked_skills:
		if skill_catalog.has(sid):
			unlocked_titles.append((skill_catalog[sid] as SkillNodeData).title)

	var receipt: Dictionary = {}
	if not is_peace_ending:
		# 1. 전쟁이 지배한 경우 (<잿빛 왕관 — 전쟁의 영수증>)
		var destroyed_elementary_schools := sum_air_sorties * 3 + total_battles_count * 2
		var polluted_water_percent := clampf(float(sum_bombings * 8 + total_battles_count * 4), 12.0, 98.0)
		if global_pollution_halved:
			polluted_water_percent = 99.0

		receipt = {
			"ending_type": EndingType.ASHEN_CROWN_WAR_RECEIPT,
			"title": "<잿빛 왕관 — 전쟁의 영수증>",
			"banner_sequence": "8BIT_VICTORY_3SEC_TO_GRAYSCALE_SILENCE",
			"top_nation_name": top_nation.nation_name,
			"local_nation_name": local_nation.nation_name,
			"unlocked_skills": unlocked_titles,
			"air_sorties": sum_air_sorties,
			"destroyed_schools": destroyed_elementary_schools,
			"total_bombings": sum_bombings,
			"polluted_water_percent": polluted_water_percent,
			"total_casualties": sum_casualties,
			"lost_families_and_friends": sum_casualties,
			"year1_happiness": snappedf(local_nation.year1_happiness, 0.1),
			"year21_displayed_happiness": snappedf(local_nation.get_displayed_happiness(), 0.1),
			"year21_real_happiness": snappedf(local_nation.real_happiness, 0.1),
			"iron_fist_exposed": local_nation.fake_happiness_active,
			"collapsed_nations_count": collapsed_nations_count,
			"ruined_nations_count": ruined_nations_count,
			"final_quote": "\"축하합니다! 당신은 잿더미의 왕이 되었습니다.\""
		}
	else:
		# 2. 평화를 지켜낸 경우 (<푸른 왕관 — 평화의 영수증>)
		var saved_military_budget := sum_peace_gold + maxi(0, (participant_count * 600) - sum_military_gold)
		var new_schools_and_hospitals := maxi(1, int(round(float(saved_military_budget) / 45.0)))

		receipt = {
			"ending_type": EndingType.BLUE_CROWN_PEACE_RECEIPT,
			"title": "<푸른 왕관 — 평화의 영수증>",
			"banner_sequence": "PIXEL_FIREWORKS_WARM_RECEIPT",
			"top_nation_name": top_nation.nation_name,
			"local_nation_name": local_nation.nation_name,
			"unlocked_skills": unlocked_titles,
			"saved_military_gold": saved_military_budget,
			"new_schools_and_hospitals": new_schools_and_hospitals,
			"joint_projects_count": sum_joint_projects,
			"restored_ruins_count": sum_ruins_restored,
			"protected_population": sum_surviving_pop,
			"initial_population": sum_initial_pop,
			"year1_happiness": snappedf(local_nation.year1_happiness, 0.1),
			"year21_real_happiness": snappedf(local_nation.real_happiness, 0.1),
			"peace_union_achieved": peace_union_achieved,
			"final_quote": "\"축하합니다! 당신은 무기가 아닌 대화로 가장 아름다운 세상을 지켜냈습니다.\""
		}

	game_ended.emit(receipt)
	if NetworkManager.is_multiplayer_active and NetworkManager.is_host:
		NetworkManager.broadcast_game_ended(receipt)
	return receipt


func set_local_player_nation(nation_id: int) -> void:
	if nations.has(nation_id):
		local_player_nation_id = nation_id
		var n: NationData = nations[nation_id]
		narration_requested.emit(
			"%s 조언자" % n.nation_name,
			"이제 [%s (%s)]의 국정을 직접 지휘합니다. 이웃 나라와의 외교 또는 정책을 선택하세요." % [
				n.nation_name, n.theme_profile.theme_name
			],
			n.archetype
		)


func get_local_nation() -> NationData:
	if nations.has(local_player_nation_id):
		return nations[local_player_nation_id]
	if not nations.is_empty():
		var first_key: int = nations.keys()[0]
		return nations[first_key]
	var fallback := NationData.new()
	fallback.setup_nation(0, "임시 왕국", "학생 1", ThemeProfile.Archetype.AGRI_WELFARE)
	return fallback


## AI(타 모둠) 국가들의 실시간 스킬 해금 및 평화/전쟁 액션 수행
var _ai_sim_enabled: bool = true

func _process_ai_nations() -> void:
	if not _ai_sim_enabled or nations.size() <= 1:
		return

	# 1. 정책 포인트(PP)가 있는 AI 국가의 테마별 스킬 해금
	for nid: int in nations.keys():
		if NetworkManager.is_nation_human_controlled(nid):
			continue
		var ai: NationData = nations[nid]
		if ai.is_collapsed or ai.policy_points <= 0:
			continue
		var preferred_order := _get_ai_skill_priority(ai.archetype)
		for sid: String in preferred_order:
			if skill_catalog.has(sid):
				var node: SkillNodeData = skill_catalog[sid]
				if ai.can_unlock_skill(node)["ok"]:
					try_unlock_skill(nid, sid)
					break

	# 2. 매 AI 틱마다 전체 AI 국가 수에 비례하여(최소 1, 최대 6개국) 외교/군사 액션 실행
	var alive_ai_ids: Array[int] = []
	for nid: int in nations.keys():
		if not NetworkManager.is_nation_human_controlled(nid) and not (nations[nid] as NationData).is_collapsed:
			alive_ai_ids.append(nid)
	if alive_ai_ids.is_empty():
		return

	var action_slots := clampi(alive_ai_ids.size() / 4, 1, 6)
	for _slot in range(action_slots):
		var actor_id: int = alive_ai_ids[randi() % alive_ai_ids.size()]
		var actor: NationData = nations[actor_id]
		if actor.neighbor_ids.is_empty():
			continue
		var target_id: int = actor.neighbor_ids[randi() % actor.neighbor_ids.size()]
		var target: NationData = nations[target_id]
		if target.is_collapsed:
			continue

		# 테마 및 시대에 따른 행동 분기
		var prefers_peace := (
			actor.archetype == ThemeProfile.Archetype.AGRI_WELFARE
			or actor.archetype == ThemeProfile.Archetype.TECH_TRADE
		)

		# 폐허 상태이고 교전 중이 아니면 AI도 전후 자력 복구 수행
		if actor.is_devastated_ruin and not actor.is_at_war():
			action_self_reconstruct(actor_id)
			continue

		if prefers_peace and not actor.at_war_with.has(target_id):
			if target.is_devastated_ruin and actor.gold >= 90:
				action_send_humanitarian_aid(actor_id, target_id)
			elif actor.gold >= 120 and randf() < 0.45:
				var projects := ["평화의 다리", "국제 학교", "친환경 발전소"]
				action_build_joint_project(actor_id, target_id, projects[randi() % projects.size()])
			elif actor.gold >= 90 and randf() < 0.35:
				action_hold_cultural_festival(actor_id, target_id)
		else:
			# 군수/독재 테마 또는 이미 교전 중인 경우: 병력 증강 후 승산이 있을 때 공격!
			if actor.gold >= 110 and actor.army_power < 22 and randf() < 0.45:
				action_recruit_military(actor_id, "army")
			elif actor.is_coastal and actor.gold >= 140 and actor.navy_power < 8 and randf() < 0.25:
				action_recruit_military(actor_id, "navy")
			elif current_year >= 8 and actor.gold >= 110 and actor.attack_cooldown_timer <= 0.0 and randf() < 0.42:
				var unit := "army"
				if actor.has_skill("mil_force_2"):
					if actor.air_force_power >= 4 and randf() < 0.35:
						unit = "air_force"
					elif actor.is_coastal and target.is_coastal and actor.navy_power >= 4 and randf() < 0.5:
						unit = "navy"
				var fc := evaluate_battle_forecast(actor_id, target_id, unit)
				if float(fc["ratio"]) >= 0.85:
					action_launch_military_strike(actor_id, target_id, unit)
				elif actor.gold >= 70:
					action_recruit_military(actor_id, "army")


func _get_ai_skill_priority(arch: ThemeProfile.Archetype) -> Array[String]:
	match arch:
		ThemeProfile.Archetype.AGRI_WELFARE:
			return ["eco_welfare_1", "dip_peace_1", "eco_welfare_2", "dip_peace_2", "eco_welfare_3", "dip_peace_3"]
		ThemeProfile.Archetype.TECH_TRADE:
			return ["eco_trade_1", "dip_peace_1", "eco_trade_2", "dip_peace_2", "eco_trade_3", "dip_peace_3"]
		ThemeProfile.Archetype.INDUSTRY_WAR:
			return ["eco_war_1", "mil_force_1", "eco_war_2", "mil_force_2", "eco_war_3"]
		ThemeProfile.Archetype.PROPAGANDA_REGIME:
			return ["pol_prop_1", "mil_force_1", "pol_prop_2", "eco_war_1", "pol_prop_3", "mil_force_2"]
	return ["eco_trade_1", "dip_peace_1"]


# =============================================================================
# 멀티플레이어 호스트 액션 검증 & 실시간 상태 스냅샷 동기화
# =============================================================================

func handle_network_action(actor_nation_id: int, action_type: String, payload: Dictionary) -> Dictionary:
	if not NetworkManager.is_host:
		return {"ok": false, "reason": "호스트 권한이 필요합니다."}
	var target_id: int = int(payload.get("target_id", 0))
	var res: Dictionary = {"ok": false, "reason": "알 수 없는 액션입니다."}
	match action_type:
		"unlock_skill":
			res = try_unlock_skill(actor_nation_id, str(payload.get("skill_id", "")))
		"peace_project":
			res = action_build_joint_project(actor_nation_id, target_id, str(payload.get("project_name", "평화의 다리")))
		"peace_aid":
			res = action_send_humanitarian_aid(actor_nation_id, target_id)
		"peace_mediate":
			res = action_mediate_peace_truce(actor_nation_id, target_id, int(payload.get("other_id", 0)))
		"peace_festival":
			res = action_hold_cultural_festival(actor_nation_id, target_id)
		"military_strike":
			res = action_launch_military_strike(actor_nation_id, target_id, str(payload.get("unit_type", "army")))
		"recruit_military":
			res = action_recruit_military(actor_nation_id, str(payload.get("unit_type", "army")))
		"political_agitate":
			res = action_political_agitation(actor_nation_id, target_id)
		"occupation_policy":
			res = action_occupation_policy(actor_nation_id, target_id, str(payload.get("policy_type", "exploit")))
		"self_reconstruct":
			res = action_self_reconstruct(actor_nation_id)
		"underground_resistance":
			res = action_underground_resistance(actor_nation_id)

	if bool(res.get("ok", false)):
		NetworkManager.broadcast_world_snapshot()
	return res


## 160x100 owner_grid를 MQTT 전송에 최적화된 RLE(Run-Length Encoding) 배열로 압축 (약 10배 절감)
func _encode_owner_grid_rle(owner_grid: Array) -> Array:
	var rle: Array = []
	if owner_grid.is_empty():
		return rle
	var cur_val := -999
	var cur_cnt := 0
	for row_var: Variant in owner_grid:
		var row: Array = row_var
		for cell_var: Variant in row:
			var v := int(cell_var)
			if v == cur_val:
				cur_cnt += 1
			else:
				if cur_cnt > 0:
					rle.append(cur_val)
					rle.append(cur_cnt)
				cur_val = v
				cur_cnt = 1
	if cur_cnt > 0:
		rle.append(cur_val)
		rle.append(cur_cnt)
	return rle


func _decode_owner_grid_rle(rle: Array) -> Array:
	var flat: Array[int] = []
	var i := 0
	while i + 1 < rle.size():
		var val := int(rle[i])
		var cnt := int(rle[i + 1])
		for _k in range(cnt):
			flat.append(val)
		i += 2
	var expected := MapGenerator.GRID_WIDTH * MapGenerator.GRID_HEIGHT
	if flat.size() != expected:
		return []
	var grid: Array = []
	var idx := 0
	for _y in range(MapGenerator.GRID_HEIGHT):
		var row: Array[int] = []
		for _x in range(MapGenerator.GRID_WIDTH):
			row.append(flat[idx])
			idx += 1
		grid.append(row)
	return grid


func _build_nation_state_dict(n: NationData) -> Dictionary:
	return {
		"pop": n.population,
		"gold": n.gold,
		"hap": snappedf(n.real_happiness, 0.1),
		"pp": n.policy_points,
		"army": n.army_power,
		"navy": n.navy_power,
		"air": n.air_force_power,
		"ruin": n.is_devastated_ruin,
		"col": n.is_collapsed,
		"col_reason": n.collapse_reason,
		"war": n.at_war_with.duplicate(),
		"skills": n.unlocked_skills.duplicate(),
		"occ_cnt": n.occupied_cells_count,
		"occ_by": n.occupied_by_nation_id,
		"blocks": n.city_blocks_owner.duplicate(),
		"blockade": snappedf(n.naval_blockade_timer, 0.1),
		"truce": snappedf(n.forced_truce_timer, 0.1),
		"plock": snappedf(n.peace_diplomacy_lock_timer, 0.1),
		"atk_cd": snappedf(n.attack_cooldown_timer, 0.1),
		"agit_cd": snappedf(n.agitation_cooldown_timer, 0.1),
		"revenge": n.revenge_buff_targets.duplicate(),
		"distrust": n.distrust_targets.duplicate(),
		"pacts": n.non_aggression_pacts.duplicate(),
		"projs": n.joint_projects_by_neighbor.duplicate(true),
		"fake_hap": n.fake_happiness_active,
		"t3_lock": n.peace_welfare_tier3_locked,
		"protest": n.is_anti_war_protesting,
		"rep_in": n.war_reparations_income,
		"rep_debt": n.war_reparations_debt,
		"garrison": n.occupation_garrison_level,
		"res_unrest": n.resistance_unrest,
		"ind_prog": n.independence_progress,
		"res_cd": snappedf(n.resistance_cooldown_timer, 0.1)
	}


## 액션 요청 학생에게 즉시 회신하는 단일 국가 전체 스냅샷 (전역 Delta 캐시를 건드리지 않음)
func build_nation_snapshot_for_feedback(target_nation_id: int) -> Dictionary:
	var n_states: Dictionary = {}
	if nations.has(target_nation_id):
		n_states[str(target_nation_id)] = _build_nation_state_dict(nations[target_nation_id])
	return {
		"year": current_year,
		"era": current_era,
		"elapsed": snappedf(elapsed_game_seconds, 0.1),
		"yr_acc": snappedf(_year_accum_seconds, 0.1),
		"ticks": total_ticks_elapsed,
		"paused": is_teacher_paused,
		"speed": speed_multiplier,
		"battles": total_battles_count,
		"peace_cnt": total_peace_actions_count,
		"peace_union": peace_union_achieved,
		"pollution": global_pollution_halved,
		"climate": climate_refugee_crisis_active,
		"terr_rev": _territory_revision,
		"nations": n_states
	}


func build_world_snapshot(force_full_territory: bool = false, commit_cache: bool = false) -> Dictionary:
	var n_states: Dictionary = {}
	var init_cache := force_full_territory and commit_cache and _last_sent_nation_states.is_empty()
	for nid: int in nations.keys():
		var n: NationData = nations[nid]
		var nid_str := str(nid)
		var full_d := _build_nation_state_dict(n)
		if force_full_territory:
			n_states[nid_str] = full_d
			if init_cache:
				_last_sent_nation_states[nid_str] = full_d.duplicate(true)
		else:
			var prev_d: Dictionary = _last_sent_nation_states.get(nid_str, {})
			if prev_d.is_empty():
				n_states[nid_str] = full_d
				if commit_cache:
					_last_sent_nation_states[nid_str] = full_d.duplicate(true)
			else:
				var delta_d: Dictionary = {}
				for k: Variant in full_d.keys():
					if not prev_d.has(k) or full_d[k] != prev_d[k]:
						delta_d[k] = full_d[k]
				if not delta_d.is_empty():
					n_states[nid_str] = delta_d
					if commit_cache:
						_last_sent_nation_states[nid_str] = full_d.duplicate(true)
	var snap := {
		"year": current_year,
		"era": current_era,
		"elapsed": snappedf(elapsed_game_seconds, 0.1),
		"yr_acc": snappedf(_year_accum_seconds, 0.1),
		"ticks": total_ticks_elapsed,
		"paused": is_teacher_paused,
		"speed": speed_multiplier,
		"battles": total_battles_count,
		"peace_cnt": total_peace_actions_count,
		"peace_union": peace_union_achieved,
		"pollution": global_pollution_halved,
		"climate": climate_refugee_crisis_active,
		"terr_rev": _territory_revision,
		"nations": n_states
	}
	# 영토 셀이 실제로 바뀐 경우(또는 신규 입장자 전체 동기화)에만 RLE 그리드 전송
	if force_full_territory or _territory_revision != _last_broadcast_terr_rev:
		snap["owner_rle"] = _encode_owner_grid_rle(map_data.get("owner_grid", []))
		if commit_cache:
			_last_broadcast_terr_rev = _territory_revision
	return snap


func apply_world_snapshot(snap: Dictionary) -> void:
	var prev_year := current_year
	current_year = int(snap.get("year", current_year))
	current_era = int(snap.get("era", current_era)) as EraPhase
	elapsed_game_seconds = float(snap.get("elapsed", elapsed_game_seconds))
	_year_accum_seconds = float(snap.get("yr_acc", _year_accum_seconds))
	total_ticks_elapsed = int(snap.get("ticks", total_ticks_elapsed))
	is_teacher_paused = bool(snap.get("paused", is_teacher_paused))
	speed_multiplier = float(snap.get("speed", speed_multiplier))
	total_battles_count = int(snap.get("battles", total_battles_count))
	total_peace_actions_count = int(snap.get("peace_cnt", total_peace_actions_count))
	peace_union_achieved = bool(snap.get("peace_union", peace_union_achieved))
	global_pollution_halved = bool(snap.get("pollution", global_pollution_halved))
	climate_refugee_crisis_active = bool(snap.get("climate", climate_refugee_crisis_active))

	# 영토 리비전이 바뀐 경우에만 RLE 압축 그리드 복원 및 인접 그래프 재계산
	var incoming_rev := int(snap.get("terr_rev", _client_terr_rev))
	var rle: Array = snap.get("owner_rle", [])
	if not rle.is_empty() and incoming_rev != _client_terr_rev and not map_data.is_empty():
		var decoded_grid := _decode_owner_grid_rle(rle)
		if not decoded_grid.is_empty():
			_client_terr_rev = incoming_rev
			_territory_revision = incoming_rev
			map_data["owner_grid"] = decoded_grid
			for nid: int in nations.keys():
				(nations[nid] as NationData).territory_cells.clear()
			for y in range(MapGenerator.GRID_HEIGHT):
				for x in range(MapGenerator.GRID_WIDTH):
					var oid: int = decoded_grid[y][x]
					if oid >= 0 and nations.has(oid):
						(nations[oid] as NationData).territory_cells.append(Vector2i(x, y))
			_rebuild_neighbor_graph_from_grid()

	var n_states: Dictionary = snap.get("nations", {})
	for nid_var: Variant in n_states.keys():
		var nid := int(nid_var)
		if not nations.has(nid):
			continue
		var d: Dictionary = n_states[nid_var]
		var n: NationData = nations[nid]
		n.population = int(d.get("pop", n.population))
		n.gold = int(d.get("gold", n.gold))
		n.real_happiness = float(d.get("hap", n.real_happiness))
		n.policy_points = int(d.get("pp", n.policy_points))
		n.army_power = int(d.get("army", n.army_power))
		n.navy_power = int(d.get("navy", n.navy_power))
		n.air_force_power = int(d.get("air", n.air_force_power))
		n.is_devastated_ruin = bool(d.get("ruin", n.is_devastated_ruin))
		n.is_collapsed = bool(d.get("col", n.is_collapsed))
		n.collapse_reason = str(d.get("col_reason", n.collapse_reason))
		n.occupied_cells_count = int(d.get("occ_cnt", n.occupied_cells_count))
		n.occupied_by_nation_id = int(d.get("occ_by", n.occupied_by_nation_id))
		n.naval_blockade_timer = float(d.get("blockade", n.naval_blockade_timer))
		n.forced_truce_timer = float(d.get("truce", n.forced_truce_timer))
		n.peace_diplomacy_lock_timer = float(d.get("plock", n.peace_diplomacy_lock_timer))
		n.attack_cooldown_timer = float(d.get("atk_cd", n.attack_cooldown_timer))
		n.agitation_cooldown_timer = float(d.get("agit_cd", n.agitation_cooldown_timer))
		n.fake_happiness_active = bool(d.get("fake_hap", n.fake_happiness_active))
		n.peace_welfare_tier3_locked = bool(d.get("t3_lock", n.peace_welfare_tier3_locked))
		n.is_anti_war_protesting = bool(d.get("protest", n.is_anti_war_protesting))
		n.war_reparations_income = int(d.get("rep_in", n.war_reparations_income))
		n.war_reparations_debt = int(d.get("rep_debt", n.war_reparations_debt))
		n.occupation_garrison_level = int(d.get("garrison", n.occupation_garrison_level))
		n.resistance_unrest = int(d.get("res_unrest", n.resistance_unrest))
		n.independence_progress = int(d.get("ind_prog", n.independence_progress))
		n.resistance_cooldown_timer = float(d.get("res_cd", n.resistance_cooldown_timer))
		if d.has("war"):
			var war_arr: Array[int] = []
			for w_v: Variant in d["war"]:
				war_arr.append(int(w_v))
			n.at_war_with = war_arr
		if d.has("skills"):
			var sk_arr: Array[String] = []
			for s_v: Variant in d["skills"]:
				sk_arr.append(str(s_v))
			n.unlocked_skills = sk_arr
		if d.has("blocks"):
			var bl_arr: Array[int] = []
			for b_v: Variant in d["blocks"]:
				bl_arr.append(int(b_v))
			n.city_blocks_owner = bl_arr
		if d.has("revenge"):
			var rv_arr: Array[int] = []
			for r_v: Variant in d["revenge"]:
				rv_arr.append(int(r_v))
			n.revenge_buff_targets = rv_arr
		if d.has("distrust"):
			var ds_arr: Array[int] = []
			for ds_v: Variant in d["distrust"]:
				ds_arr.append(int(ds_v))
			n.distrust_targets = ds_arr
		if d.has("pacts"):
			var pk_arr: Array[int] = []
			for p_v: Variant in d["pacts"]:
				pk_arr.append(int(p_v))
			n.non_aggression_pacts = pk_arr
		if d.has("projs") and d["projs"] is Dictionary:
			var restored_projs: Dictionary = {}
			var raw_projs: Dictionary = d["projs"]
			for k_var: Variant in raw_projs.keys():
				var p_list: Array = []
				if raw_projs[k_var] is Array:
					for item_v: Variant in raw_projs[k_var]:
						p_list.append(str(item_v))
				restored_projs[int(k_var)] = p_list
			n.joint_projects_by_neighbor = restored_projs
		n._update_archetype_from_skills()
		n._refresh_territory_state()

	teacher_control_changed.emit(is_teacher_paused, speed_multiplier)
	var year_progress := clampf(_year_accum_seconds / REAL_SECONDS_PER_YEAR, 0.0, 1.0)
	var total_duration := float(MAX_YEARS) * REAL_SECONDS_PER_YEAR
	var remaining := maxf(0.0, total_duration - elapsed_game_seconds)
	time_updated.emit(current_year, year_progress, remaining)
	if current_year != prev_year:
		year_changed.emit(current_year, current_era, get_era_title(current_era))
	resource_tick_processed.emit(total_ticks_elapsed)


