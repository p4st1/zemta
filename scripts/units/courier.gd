class_name Courier
extends Actor
## Курьер героя: маленький воздушный шар, который возит предметы из тайника у фонтана.
##
## У каждого героя свой курьер (owner_hero). Доставка — order_deliver():
##   FETCH   — летит к фонтану и забирает тайник героя;
##   DELIVER — летит за героем и отдаёт вещи в сумку (что не влезло — везёт обратно);
##   RETURN  — возвращается к фонтану и выкладывает остатки в тайник.
##
## Летает: идёт к точке напрямую, без навигационной сетки (над деревьями и обрывами).
## Сам не атакует. Его можно убить — убийца получает KILL_GOLD, а шар через
## RESPAWN_TIME снова появляется у фонтана. Груз при этом не пропадает: курьер
## выложит его в тайник, когда снова окажется дома.

signal job_changed(job: Job)

enum Job { IDLE, FETCH, DELIVER, RETURN }

const MOVE_SPEED := 4.5
const MAX_HEALTH := 300.0
const RESPAWN_TIME := 60.0
## Золото герою, который сбил курьера.
const KILL_GOLD := 100
## Груз передаётся, когда курьер подлетел к герою на это расстояние.
const HANDOFF_RANGE := 2.0
## Куда лететь за героем: обновляем точку, если герой ушёл дальше этого.
const FOLLOW_REPATH := 0.5
## Где висит корзина и где рисовать полоску здоровья (над шаром).
const FLY_HEIGHT := 1.3
const BAR_HEIGHT := 4.5
## Насколько в сторону от фонтана стоит курьер дома.
const HOME_SIDE_OFFSET := 6.0
## Шар крупнее «настоящего» размера, чтобы его было видно сверху.
const VISUAL_SCALE := 1.3

const BOB_SPEED := 2.2
const BOB_HEIGHT := 0.12
const MAX_TILT := 0.18

## Чей это курьер.
var owner_hero: Hero = null
## С какой стороны от фонтана стоит дома (+1 / -1), чтобы курьеры союзников не слипались.
var home_side := 1.0
var job: Job = Job.IDLE
## Что везёт сейчас (предметы из тайника героя).
var cargo: Array[Item] = []
var respawn_left := 0.0

var _visual: Node3D = null
var _balloon: Node3D = null
var _flame: MeshInstance3D = null
var _parcel: MeshInstance3D = null
var _bob_phase := 0.0
var _tilt := 0.0


static func create(p_owner: Hero, p_home_side := 1.0) -> Courier:
	var courier := Courier.new()
	courier.owner_hero = p_owner
	courier.home_side = p_home_side
	courier.team = p_owner.team
	courier.kind = Kind.COURIER
	courier.unit_name = "Курьер"
	courier.base_max_health = MAX_HEALTH
	courier.base_health_regen = 1.0
	courier.base_armor = 0.0
	courier.base_magic_resist = 0.0
	courier.base_damage_min = 0.0
	courier.base_damage_max = 0.0
	courier.base_attack_range = 0.0
	courier.base_move_speed = MOVE_SPEED
	courier.auto_attack = false
	courier.acquisition_range = 0.0
	courier.collision_radius = 0.45
	courier.position = courier.get_home_point()
	return courier


func _ready() -> void:
	super()
	add_to_group("couriers")
	_bob_phase = randf() * TAU
	_build_visual()


func _physics_process(delta: float) -> void:
	if is_dead:
		respawn_left -= delta
		if respawn_left <= 0.0:
			_respawn()
	else:
		_update_job()
	super(delta)


func _process(delta: float) -> void:
	_animate(delta)


## Место курьера у своего фонтана (сбоку, чтобы не мешать героям).
func get_home_point() -> Vector3:
	var fountain := MapLayout.get_fountain_position(team)
	var to_center := Vector3(-fountain.x, 0.0, -fountain.z).normalized()
	return fountain + to_center.cross(Vector3.UP) * HOME_SIDE_OFFSET * home_side


## Курьер у фонтана — может забрать тайник или выложить груз.
func is_at_fountain() -> bool:
	return flat_distance_to(MapLayout.get_fountain_position(team)) <= Hero.SHOP_RADIUS


## Летит домой, к фонтану.
func order_go_home() -> void:
	order_move(get_home_point())


# --- Доставка ---------------------------------------------------------------------------

## Почему сейчас нельзя заказать доставку ("" — можно).
func get_deliver_error() -> String:
	if is_dead:
		return "Курьер погиб — вернётся через %d сек." % ceili(respawn_left)
	if owner_hero == null or not is_instance_valid(owner_hero):
		return "Некому везти"
	if owner_hero.is_dead:
		return "Герой мёртв — тайник достанется ему у фонтана"
	if job == Job.FETCH or job == Job.DELIVER:
		return "Курьер уже в пути"
	if cargo.is_empty() and not owner_hero.has_stash_items():
		return "Тайник пуст"
	return ""


## Забрать тайник героя у фонтана и привезти ему. true — курьер отправился.
func order_deliver() -> bool:
	if not get_deliver_error().is_empty():
		return false
	if is_at_fountain():
		_load_stash()
		_set_job(Job.DELIVER)
	else:
		_set_job(Job.FETCH)
		order_go_home()
	return true


## Что курьер делает сейчас — для подсказки в интерфейсе.
func get_status_text() -> String:
	if is_dead:
		return "погиб, %d сек." % ceili(respawn_left)
	match job:
		Job.FETCH:
			return "летит за вещами"
		Job.DELIVER:
			return "везёт вещи"
		Job.RETURN:
			return "возвращается"
	return "у фонтана" if is_at_fountain() else "в пути"


func _update_job() -> void:
	match job:
		Job.FETCH:
			if is_at_fountain():
				_load_stash()
				_set_job(Job.DELIVER if not cargo.is_empty() else Job.IDLE)
		Job.DELIVER:
			if owner_hero == null or not is_instance_valid(owner_hero) or owner_hero.is_dead or cargo.is_empty():
				_go_back()
			elif flat_distance_to(owner_hero.global_position) <= HANDOFF_RANGE:
				_hand_over()
				_go_back()
			elif order != Order.MOVE or order_point.distance_to(owner_hero.global_position) > FOLLOW_REPATH:
				order_move(owner_hero.global_position)
		Job.RETURN, Job.IDLE:
			# Дома выкладываем остатки груза в тайник (и после возрождения тоже).
			if not cargo.is_empty() and is_at_fountain():
				_unload_cargo()
			if job == Job.RETURN and flat_distance_to(get_home_point()) <= ARRIVE_DISTANCE + 0.1:
				_set_job(Job.IDLE)


func _load_stash() -> void:
	if owner_hero != null and is_instance_valid(owner_hero):
		cargo.append_array(owner_hero.take_all_stash())
	_update_parcel()


func _hand_over() -> void:
	var left: Array[Item] = []
	for item in cargo:
		if not owner_hero.receive_item(item):
			left.append(item)
	cargo = left
	_update_parcel()


func _unload_cargo() -> void:
	var left: Array[Item] = []
	for item in cargo:
		if owner_hero == null or not is_instance_valid(owner_hero) or not owner_hero.put_into_stash(item):
			left.append(item)
	cargo = left
	_update_parcel()


func _go_back() -> void:
	_set_job(Job.RETURN)
	order_go_home()


func _set_job(new_job: Job) -> void:
	if job == new_job:
		return
	job = new_job
	job_changed.emit(job)


func _update_parcel() -> void:
	if _parcel != null:
		_parcel.visible = not cargo.is_empty()


# --- Полёт ----------------------------------------------------------------------------

## Навигационная сетка не нужна: курьер летит по прямой.
func _create_nav_agent() -> void:
	pass


# --- Смерть и возрождение -------------------------------------------------------------

func _on_death(killer: Unit) -> void:
	super(killer)
	respawn_left = RESPAWN_TIME
	_set_job(Job.IDLE)
	if _visual == null:
		return
	# Шар сдувается и падает, корзина — на землю, потом всё исчезает.
	var tween := create_tween()
	tween.set_parallel()
	tween.tween_property(_balloon, "scale", Vector3(0.6, 0.25, 0.6), 0.5)
	tween.tween_property(_visual, "position:y", -(FLY_HEIGHT - 0.15) * VISUAL_SCALE, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(_visual, "rotation:z", 0.9, 0.6)
	tween.set_parallel(false)
	tween.tween_interval(1.0)
	tween.tween_callback(func() -> void: _visual.visible = false)


func _respawn() -> void:
	global_position = get_home_point()
	revive()
	if _visual != null:
		_visual.visible = true
		_visual.position.y = 0.0
		_visual.rotation = Vector3.ZERO
		_balloon.scale = Vector3.ONE


# --- Внешний вид ----------------------------------------------------------------------

func _build_visual() -> void:
	var team_cloth := BuildingKit.cloth(team)
	var team_trim := BuildingKit.trim(team)
	var wicker := _material(Color(0.62, 0.45, 0.24))
	var rope := _material(Color(0.85, 0.80, 0.68))
	var canvas := _material(Color(0.93, 0.90, 0.82))

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_visual.scale = Vector3.ONE * VISUAL_SCALE
	var lift := Node3D.new()
	lift.position.y = FLY_HEIGHT
	_visual.add_child(lift)

	# Корзина: плетёный шестигранник с ободком и посылка внутри (видна, когда есть груз).
	BuildingKit.part(lift, BuildingKit.prism(6, 0.22, 0.27, 0.3), wicker)
	BuildingKit.part(lift, BuildingKit.band(6, 0.29, 0.24, 0.05), team_trim, Vector3(0.0, 0.29, 0.0))
	_parcel = BuildingKit.part(lift, BuildingKit.box(Vector3(0.2, 0.14, 0.16)), canvas, Vector3(0.03, 0.34, 0.0),
			Vector3(0.0, 0.4, 0.0))
	_update_parcel()

	# Стропы от корзины к шару.
	for i in 4:
		var angle := TAU * i / 4.0 + PI / 4.0
		var bottom := Vector3(cos(angle) * 0.24, 0.3, sin(angle) * 0.24)
		var top := Vector3(cos(angle) * 0.42, 1.05, sin(angle) * 0.42)
		var line := BuildingKit.part(lift, BuildingKit.box(Vector3(0.025, bottom.distance_to(top), 0.025)), rope,
				(bottom + top) * 0.5)
		line.basis = Basis(Quaternion(Vector3.UP, (top - bottom).normalized()))

	# Огонь горелки.
	var flame_mesh := SphereMesh.new()
	flame_mesh.radius = 0.07
	flame_mesh.height = 0.18
	_flame = BuildingKit.part(lift, flame_mesh, BuildingKit.crystal(Color(1.0, 0.6, 0.2), 3.0), Vector3(0.0, 0.62, 0.0))

	# Шар: оболочка цвета команды, полосы и макушка — отделкой.
	_balloon = Node3D.new()
	_balloon.position.y = 1.55
	lift.add_child(_balloon)
	var envelope := SphereMesh.new()
	envelope.radius = 0.62
	envelope.height = 1.45
	envelope.radial_segments = 16
	envelope.rings = 10
	BuildingKit.part(_balloon, envelope, team_cloth)
	BuildingKit.part(_balloon, BuildingKit.band(16, 0.635, 0.6, 0.12), team_trim, Vector3(0.0, -0.05, 0.0))
	BuildingKit.part(_balloon, BuildingKit.prism(8, 0.3, 0.12, 0.2), team_trim, Vector3(0.0, -0.78, 0.0))
	var cap := SphereMesh.new()
	cap.radius = 0.2
	cap.height = 0.2
	cap.is_hemisphere = true
	BuildingKit.part(_balloon, cap, team_trim, Vector3(0.0, 0.66, 0.0))


func _animate(delta: float) -> void:
	if _visual == null or is_dead:
		return
	_bob_phase += delta * BOB_SPEED
	_visual.position.y = sin(_bob_phase) * BOB_HEIGHT
	# В полёте шар чуть кренится вперёд, на месте — выравнивается.
	_tilt = move_toward(_tilt, MAX_TILT if is_moving else 0.0, delta * 0.6)
	_visual.rotation.x = -_tilt
	if _flame != null:
		_flame.scale = Vector3.ONE * (0.85 + 0.2 * sin(_bob_phase * 7.3))


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material
