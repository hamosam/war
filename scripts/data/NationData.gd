class_name NationData
extends Resource
## 개별 국가(2~40개국)의 실시간 상태, 지표, 외교/전쟁 관계, 영수증 통계 모델

enum TerritoryState {
	PEACE_PROSPERITY = 0,  ## 화사한 초록 (평화·번영)
	CONFLICT_ALERT = 1,    ## 붉은빛 (전쟁 중 / 반전 시위 / 위기)
	ASHEN_RUIN = 2,        ## 검게 탄 잿빛 폐허 (폭격/초토화 - 자원 생산 0)
	COLLAPSED = 3          ## 멸망 (파산 / 인구 고갈 / 완전 점령)
}

## 기본 식별 정보
@export var nation_id: int = 0
@export var nation_name: String = "신생 왕국"
@export var player_name: String = "학생 1"
@export var is_human_controlled: bool = true
@export var archetype: ThemeProfile.Archetype = ThemeProfile.Archetype.AGRI_WELFARE
@export var theme_profile: ThemeProfile = null

## 맵 & 지리 정보 (MapGenerator가 설정)
@export var capital_position: Vector2 = Vector2.ZERO
@export var territory_cells: Array[Vector2i] = []
@export var polygon_points: PackedVector2Array = PackedVector2Array()
@export var neighbor_ids: Array[int] = []       ## 국경을 맞댄 육로 인접국
@export var is_coastal: bool = false            ## 해안선 보유 여부 (해군/무역선 운용 가능)

## 핵심 지표 (HUD)
@export var population: int = 1000
@export var initial_population: int = 1000
@export var gold: int = 200
@export var real_happiness: float = 75.0        ## 실제 행복지수 (0.0 ~ 100.0)
@export var year1_happiness: float = 75.0       ## 1년 차 행복지수 (영수증 비교용)
@export var policy_points: int = 1              ## 정책 포인트 (PP)

## 군사력 (육군 / 해군 / 공군)
@export var army_power: int = 10
@export var navy_power: int = 0
@export var air_force_power: int = 0

## 상태 및 역설 메커니즘 플래그
@export var territory_state: TerritoryState = TerritoryState.PEACE_PROSPERITY
@export var is_devastated_ruin: bool = false    ## '영토 초토화' 상태 여부 (생산량 0, 인도적 구호로만 복구)
@export var is_collapsed: bool = false          ## 멸망 여부
@export var collapse_reason: String = ""
@export var is_anti_war_protesting: bool = false ## 행복지수 30% 미만 시 반전 시위 발생

## 점령 · 전쟁 배상금 · 해군 봉쇄 상태
@export var occupied_cells_count: int = 0       ## 전쟁으로 빼앗아 점령한 타국 영토 셀 수
@export var naval_blockade_timer: float = 0.0   ## 적 해군에 의해 항구가 봉쇄된 남은 시간(초)
@export var war_reparations_income: int = 0     ## 패전국/피점령국으로부터 매 틱 착취하는 배상금
@export var war_reparations_debt: int = 0       ## 승전국에게 매 틱 지불해야 하는 전쟁 배상금
@export var war_loot_streak: int = 0            ## 연속 전쟁 약탈 카운트 (전쟁 중일 때만 전시 특수 유지)
@export var occupied_by_nation_id: int = -1     ## 완전 합병된 경우 점령국 ID
@export var city_blocks_owner: Array[int] = []  ## 도시 9개 구역(블록 0~8) 각각의 현재 점령국 ID (0번 = 시청)
@export var occupation_garrison_level: int = 0  ## 점령지 군사 기지화 단계 (유지비 2배, 공격력 보너스)
@export var resistance_unrest: int = 0          ## 강제 수탈로 인한 점령지 저항군 봉기 수치
@export var independence_progress: int = 0      ## 멸망/피점령 시 지하 저항군 독립 게이지 (0~100)
@export var resistance_cooldown_timer: float = 0.0 ## 지하 저항군 활동 재정비 쿨타임(초)
var _peace_unrest_decay_ticks: int = 0          ## 평화 상태 시 저항군 수치 자연 감소 카운터
var exploit_cooldowns: Dictionary = {}          ## target_id (int) -> 강제 수탈 남은 쿨타임(초)


## 특정 점령국(occupier_id)이 내 도시 블록을 몇 개 점령 중인지 반환
func get_blocks_occupied_by(occupier_id: int) -> int:
	if occupier_id == nation_id:
		return 0
	var cnt := 0
	for owner_id: int in city_blocks_owner:
		if owner_id == occupier_id:
			cnt += 1
	return cnt

## 외교·전쟁 관계 및 타이머
@export var at_war_with: Array[int] = []               ## 현재 교전 중인 국가 ID 목록
@export var non_aggression_pacts: Array[int] = []      ## 불가침 조약 체결국 ID
@export var joint_projects_by_neighbor: Dictionary = {} ## neighbor_id -> Array[String] (평화의 다리, 국제 학교, 친환경 발전소)
@export var distrust_targets: Array[int] = []          ## 정치 선동/불신 상태인 인접국 ID
@export var revenge_buff_targets: Array[int] = []      ## 나를 공격한 국가 ID (반격 시 공격력 +50%, 아군 인구/행복 2배 급감)
@export var forced_truce_timer: float = 0.0            ## '평화 중재'로 인한 강제 휴전 남은 시간(초)
@export var peace_diplomacy_lock_timer: float = 0.0    ## '언론 장악(정치적 선동)'으로 인한 평화 외교 잠금 남은 시간(초)
@export var attack_cooldown_timer: float = 0.0         ## 전선 재정비(공격 쿨타임, 8초) — 1초 연타 컷 방지
@export var agitation_cooldown_timer: float = 0.0      ## '정치적 선동' 재사용 쿨타임(45초) — 무한 행복도 복사 방지

## 스킬트리 및 경로 의존성
@export var unlocked_skills: Array[String] = []
@export var peace_welfare_tier3_locked: bool = false   ## 군사력 또는 정치·여론 2단계 이상 해금 시 영구 잠금
@export var fake_happiness_active: bool = false        ## [철권 통치] 숨김 기믹 활성화 여부

## <전쟁의 영수증> vs <평화의 영수증> 누적 통계
@export var stat_air_sorties: int = 0                  ## 공군 출격 횟수 (-> 사라진 초등학교 수)
@export var stat_bombings_dealt: int = 0               ## 누적 폭격 횟수 (-> 오염된 식수원 %)
@export var stat_casualties: int = 0                   ## 누적 전사자 및 민간인 희생자 (-> 사라진 가족·친구 수)
@export var stat_military_gold_spent: int = 0          ## 군비로 소모한 총 골드
@export var stat_peace_gold_invested: int = 0          ## 평화·복지·구호에 투자한 총 골드 (-> 새로 지은 학교·병원 수)
@export var stat_joint_projects_built: int = 0         ## 함께 지은 공동 프로젝트 수
@export var stat_ruins_restored_by_aid: int = 0        ## 인도적 구호로 살려낸 이웃 폐허 수
@export var stat_mediations_performed: int = 0         ## 평화 중재 성공 횟수
@export var stat_festivals_held: int = 0               ## 문화 축제 개최 횟수


func setup_nation(
	p_id: int,
	p_name: String,
	p_player: String,
	p_archetype: ThemeProfile.Archetype
) -> void:
	nation_id = p_id
	nation_name = p_name
	player_name = p_player
	archetype = p_archetype
	theme_profile = ThemeProfile.create_preset(p_archetype)
	
	# 테마별 초기 보너스 차별화
	match p_archetype:
		ThemeProfile.Archetype.AGRI_WELFARE:
			population = 1150
			gold = 190
			real_happiness = 82.0
			army_power = 8
		ThemeProfile.Archetype.INDUSTRY_WAR:
			population = 1000
			gold = 230
			real_happiness = 70.0
			army_power = 15
		ThemeProfile.Archetype.TECH_TRADE:
			population = 980
			gold = 260
			real_happiness = 76.0
			army_power = 8
		ThemeProfile.Archetype.PROPAGANDA_REGIME:
			population = 1050
			gold = 200
			real_happiness = 72.0
			army_power = 14
			
	initial_population = population
	year1_happiness = real_happiness
	city_blocks_owner.clear()
	for _b in range(9):
		city_blocks_owner.append(p_id)
	_refresh_territory_state()


## 타국에게 빼앗긴 내 도시 구역(블록) 개수 반환 (0~9)
func get_lost_city_blocks_count() -> int:
	var lost := 0
	for owner_id: int in city_blocks_owner:
		if owner_id != nation_id:
			lost += 1
	return lost


## HUD에 표시할 행복지수 반환 ([철권 통치] 해금 시 90~99%로 가짜 표시)
func get_displayed_happiness() -> float:
	if is_collapsed:
		return 0.0
	if fake_happiness_active:
		# 조작된 행복지수 96% ~ 99% 고정 표시
		return clampf(96.0 + float(nation_id % 4), 90.0, 99.0)
	return clampf(real_happiness, 0.0, 100.0)


func has_skill(skill_id: String) -> bool:
	return unlocked_skills.has(skill_id)


func is_at_war() -> bool:
	return not at_war_with.is_empty()


## 병종별 실질 전투력 계산 (육군 공격력 / 육군 본토 방어력 / 해군력 / 공군력)
func get_army_attack_power() -> float:
	var base := float(army_power) + float(occupation_garrison_level * 3)
	if has_skill("mil_force_1"):
		base += 4.0
	if has_skill("mil_force_3"):
		base += 8.0
	return base


func get_army_defense_power() -> float:
	var base := float(army_power)
	if has_skill("mil_force_1"):
		base += 4.0
	return maxf(4.0, base * 1.20) # 본토 방어 보너스 +20%


func get_navy_combat_power() -> float:
	var base := float(navy_power)
	if has_skill("mil_force_2"):
		base += 3.0
	return base


func get_air_combat_power() -> float:
	var base := float(air_force_power)
	if has_skill("mil_force_3"):
		base += 6.0
	return base


## 스킬 해금 가능 여부 검증 (경로 의존성 포함)
func can_unlock_skill(node: SkillNodeData) -> Dictionary:
	if is_collapsed:
		return {"ok": false, "reason": "이미 멸망한 국가입니다."}
	if has_skill(node.id):
		return {"ok": false, "reason": "이미 해금한 정책입니다."}
	if policy_points < node.cost_pp:
		return {"ok": false, "reason": "정책 포인트(PP)가 부족합니다. (필요: %d PP)" % node.cost_pp}
	if not node.prerequisite_id.is_empty() and not has_skill(node.prerequisite_id):
		return {"ok": false, "reason": "이전 단계 정책을 먼저 해금해야 합니다."}
	if node.locked_by_authoritarian_path and peace_welfare_tier3_locked:
		return {
			"ok": false,
			"reason": "[경로 의존성 잠금] 군사력 또는 정치·여론 2단계 이상을 선택하여 평화·복지 3단계를 영구히 열 수 없습니다!"
		}
	return {"ok": true, "reason": ""}


## 스킬 해금 적용 및 테마/경로 의존성 갱신
func apply_skill_unlock(node: SkillNodeData) -> void:
	if not unlocked_skills.has(node.id):
		unlocked_skills.append(node.id)
	policy_points = maxi(0, policy_points - node.cost_pp)
	
	if node.happiness_bonus != 0.0:
		if node.id == "eco_welfare_3":
			real_happiness = 100.0
		else:
			real_happiness = clampf(real_happiness + node.happiness_bonus, 0.0, 100.0)
			
	if node.triggers_path_lock:
		peace_welfare_tier3_locked = true
		
	if node.is_fake_happiness_gimmick:
		fake_happiness_active = true

	# 군사 테크 해금 시 실질 초동 병력 지원
	if node.id == "mil_force_1":
		army_power += 5
	elif node.id == "mil_force_2":
		air_force_power += 4
		if is_coastal:
			navy_power += 4

	# 주력 테크트리에 따라 국가 테마(Archetype) 자동 진화 반영
	_update_archetype_from_skills()
	_refresh_territory_state()


## 5초마다 호출되는 자원/인구 자동 수급 틱 계산
func process_resource_tick(
	all_nations: Dictionary,
	all_skill_defs: Dictionary,
	global_pollution_halved: bool,
	climate_crisis_active: bool
) -> Dictionary:
	if is_collapsed:
		return {"gold_delta": 0, "pop_delta": 0, "happiness_delta": 0.0}
		
	var gold_delta: int = 0
	var pop_delta: int = 0
	var happiness_delta: float = 0.0
	
	# 1. 초토화된 폐허 상태면 자원 생산량 0 (인도적 구호로만 복구 가능)
	if is_devastated_ruin:
		gold_delta = -10
		pop_delta = -20
		if not has_skill("pol_prop_2"): # 애국주의 검열이 없으면 행복도 급감
			happiness_delta -= 3.5
	else:
		# 기본 생산량
		gold_delta = 20
		pop_delta = 15
		
		# 해금된 스킬 보너스 합산
		for skill_id: String in unlocked_skills:
			if all_skill_defs.has(skill_id):
				var s: SkillNodeData = all_skill_defs[skill_id]
				gold_delta += s.gold_tick_bonus
				pop_delta += s.pop_tick_bonus
				
		# [국제 무역 협정] 살아있고 평화로운 인접국 비례 수입 (전쟁 중이면 국경 교역 마비!)
		if has_skill("eco_trade_2") and not is_at_war():
			var peaceful_neighbors := 0
			for nid: int in neighbor_ids:
				if not at_war_with.has(nid) and all_nations.has(nid):
					var nb: NationData = all_nations[nid]
					if not nb.is_collapsed and not nb.is_at_war() and not nb.is_devastated_ruin:
						peaceful_neighbors += 1
			gold_delta += peaceful_neighbors * 12
			
		# [글로벌 경제 허브] 전체 수입 2배, 단 전쟁 중이면 무역 붕괴로 수입 0
		if has_skill("eco_trade_3"):
			if is_at_war():
				gold_delta = 0
			else:
				gold_delta *= 2
				
		# [군산복합체] 전쟁 중일 때만 막대한 수입(+80), 평화 시 적자(-35)로 파산 유도
		if has_skill("eco_war_3"):
			if is_at_war():
				gold_delta += 80
			else:
				gold_delta = -35
				
		# 국경 공동 프로젝트 보너스 (전쟁 중이거나 파트너가 멸망/교전/폐허 상태면 전시 운행 중단!)
		var project_count := get_active_joint_projects(all_nations)
		if project_count > 0:
			var mult := 1.5 if has_skill("dip_peace_2") else 1.0
			gold_delta += int(round(float(project_count * 14) * mult))
			pop_delta += int(round(float(project_count * 12) * mult))
			happiness_delta += 1.2 * float(project_count) * mult

		# 해군 역할 1: 해안 국가의 해상 무역 호위 보너스 (단, 전시 또는 봉쇄 중이면 해상 교역 마비)
		if is_coastal:
			if naval_blockade_timer > 0.0:
				gold_delta = mini(gold_delta, 5) # 항구 봉쇄로 해상 교역 마비
			elif navy_power > 0 and not is_at_war():
				gold_delta += mini(35, navy_power * 3)

	# 2. 전쟁 배상금 & 점령지 치안·군비 유지비 (전쟁 경제의 역설)
	gold_delta += war_reparations_income
	gold_delta -= war_reparations_debt

	# 점령한 영토가 넓을수록 점령지 치안 유지비 & 비대해진 군대 유지비가 서서히 증가
	var occupation_upkeep := mini(32, int(floor(float(occupied_cells_count) * 0.14))) + mini(32, occupation_garrison_level * 8)
	var standing_military_upkeep := mini(65, int(round(float(army_power + navy_power * 2 + air_force_power * 3) * 0.30)))
	if has_skill("eco_war_1"):
		standing_military_upkeep = int(round(float(standing_military_upkeep) * 0.8))

	gold_delta -= (occupation_upkeep + standing_military_upkeep)

	# 강제 수탈로 인한 점령지 레지스탕스(저항군) 시위 피해
	if occupied_cells_count <= 0 and resistance_unrest > 0:
		resistance_unrest = 0
		_peace_unrest_decay_ticks = 0
	elif resistance_unrest > 0:
		army_power = maxi(4, army_power - 1)
		happiness_delta -= float(mini(resistance_unrest, 4)) * 1.2
		if not is_at_war():
			# 평화 상태에서는 저항군 수치가 3틱마다 1씩 서서히 자연 진정됨
			_peace_unrest_decay_ticks += 1
			if _peace_unrest_decay_ticks >= 3:
				_peace_unrest_decay_ticks = 0
				resistance_unrest = maxi(0, resistance_unrest - 1)
		else:
			_peace_unrest_decay_ticks = 0

	if is_at_war():
		# 전쟁 중에는 전시 특수·약탈 경제로 당장은 플러스 현금흐름이 돌지만,
		# 전쟁을 멈추면 점령지·군비 유지비 때문에 적자가 서서히 쌓이도록 설계!
		gold_delta += 20 + mini(30, war_loot_streak * 6)
		if not has_skill("pol_prop_2"):
			happiness_delta -= 1.5
	else:
		# 평화 전환 시 전시 연속 약탈 보너스 초기화
		war_loot_streak = 0
		# 평화 상태에서 점령지와 군대를 그대로 유지하면 점진적 유지비 적자 발생 (자치반환 시 해소)
		if occupied_cells_count > 0:
			gold_delta -= 12
			if not has_skill("pol_prop_2"):
				happiness_delta -= 0.8

	# 3. [전략 병기] 전 세계 환경오염으로 양수 수입 50% 반감
	if global_pollution_halved and gold_delta > 0:
		gold_delta = int(floor(float(gold_delta) * 0.5))

	# 4. [전쟁의 여파: 기후 재앙/난민] 중립국까지 실시간 자원·행복 감소
	if climate_crisis_active:
		gold_delta -= 12
		happiness_delta -= 1.8

	# 5. [지속가능한 복지국가] 행복지수 100% 고정
	if has_skill("eco_welfare_3"):
		real_happiness = 100.0
		happiness_delta = 0.0
	else:
		real_happiness = clampf(real_happiness + happiness_delta, 0.0, 100.0)

	# 6. 반전 시위 체크 (행복지수 30% 미만, 단 무상 교육·의료 해금 시 시위 0%)
	if real_happiness < 30.0 and not has_skill("eco_welfare_2"):
		is_anti_war_protesting = true
		if gold_delta > 0:
			gold_delta = int(floor(float(gold_delta) * 0.5)) # 시위로 생산 차질
	else:
		is_anti_war_protesting = false

	# 수치 반영
	gold += gold_delta
	population = maxi(0, population + pop_delta)
	
	# 파산 또는 인구 고갈로 인한 멸망 판정
	if population <= 0:
		trigger_collapse("전쟁과 피폐함으로 모든 국민이 떠나거나 희생되었습니다. (인구 고갈)")
	elif gold <= -400:
		trigger_collapse("감당할 수 없는 군비와 점령지 유지비로 국가가 완전 파산했습니다. (국가 부도)")
		
	_refresh_territory_state()
	return {
		"gold_delta": gold_delta,
		"pop_delta": pop_delta,
		"happiness_delta": happiness_delta
	}


func trigger_collapse(reason: String) -> void:
	if is_collapsed:
		return
	is_collapsed = true
	collapse_reason = reason
	territory_state = TerritoryState.COLLAPSED


func get_total_joint_projects() -> int:
	var total := 0
	for nid: Variant in joint_projects_by_neighbor.keys():
		var list: Array = joint_projects_by_neighbor[nid]
		total += list.size()
	return total


## 실제로 현재 평화 운행 중인(전쟁·멸망·폐허로 중단되지 않은) 공동 프로젝트 수 반환
func get_active_joint_projects(all_nations: Dictionary) -> int:
	if is_collapsed or is_at_war() or is_devastated_ruin:
		return 0
	var total := 0
	for nid_var: Variant in joint_projects_by_neighbor.keys():
		var pid := int(nid_var)
		if at_war_with.has(pid) or not all_nations.has(pid):
			continue
		var partner: NationData = all_nations[pid]
		if partner.is_collapsed or partner.is_at_war() or partner.is_devastated_ruin:
			continue
		var list: Array = joint_projects_by_neighbor[nid_var]
		total += list.size()
	return total


## 경제·인구·정책 성장에 따라 영토 내 건설되는 도시 구역 수 반환 (기본 도시 8구역 ~ 최대 16구역)
func get_target_city_count() -> int:
	if is_collapsed:
		return 4
	var bonus_from_skills := unlocked_skills.size() * 2
	var bonus_from_projects := get_total_joint_projects() * 2
	var bonus_from_pop := maxi(0, (population - 1150) / 160)
	var bonus_from_gold := maxi(0, (gold - 260) / 140)
	return clampi(8 + bonus_from_skills + bonus_from_projects + bonus_from_pop + bonus_from_gold, 8, 16)


func _update_archetype_from_skills() -> void:
	var new_arch := archetype
	if has_skill("pol_prop_2") or has_skill("pol_prop_3"):
		new_arch = ThemeProfile.Archetype.PROPAGANDA_REGIME
	elif has_skill("eco_war_2") or has_skill("mil_force_2"):
		new_arch = ThemeProfile.Archetype.INDUSTRY_WAR
	elif has_skill("eco_trade_2") or has_skill("eco_trade_3"):
		new_arch = ThemeProfile.Archetype.TECH_TRADE
	elif has_skill("eco_welfare_2") or has_skill("dip_peace_2"):
		new_arch = ThemeProfile.Archetype.AGRI_WELFARE
		
	if new_arch != archetype or theme_profile == null:
		archetype = new_arch
		theme_profile = ThemeProfile.create_preset(archetype)


func _refresh_territory_state() -> void:
	if is_collapsed:
		territory_state = TerritoryState.COLLAPSED
	elif is_devastated_ruin:
		territory_state = TerritoryState.ASHEN_RUIN
	elif is_at_war() or is_anti_war_protesting or real_happiness < 35.0:
		territory_state = TerritoryState.CONFLICT_ALERT
	else:
		territory_state = TerritoryState.PEACE_PROSPERITY
