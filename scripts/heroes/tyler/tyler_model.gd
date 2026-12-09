class_name TylerModel
extends RefCounted
## Внешний вид Тайлера: модель assets/heroes/tyler/tyler.glb (собирается
## tools/blender/tyler_import.py) со скелетом и клипами idle, run, attack, cast, death.
## Мыло, пока оно есть, — в правом кулаке (сокет hand_item.R).
## Только картинка: что происходит в игре, решает Tyler.

const MODEL := preload("res://assets/heroes/tyler/tyler.glb")

## Смена клипов — плавная, за столько секунд.
const ANIMATION_BLEND := 0.14
## При этой скорости (м/с) клип run играет со скоростью 1: ноги не скользят по земле.
const RUN_REFERENCE_SPEED := 1.75
## Момент удара в клипе attack (кадр 7 из 30 в секунду): подгоняется под attack_point.
const ATTACK_HIT_TIME := 7.0 / 30.0

var hero: Tyler = null

var _body: Node3D = null
var _animation: AnimationPlayer = null
var _soap_in_hand: MeshInstance3D = null


func _init(p_hero: Tyler) -> void:
	hero = p_hero


## Собирает модель (вызывает Tyler._build_visual).
func build() -> Node3D:
	var visual := Node3D.new()
	_body = MODEL.instantiate() as Node3D
	_body.name = "Body"
	visual.add_child(_body)
	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"run"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation.animation_finished.connect(_on_animation_finished)

	# Кусок мыла в правом кулаке, пока его не бросили.
	var skeleton := _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var socket := BoneAttachment3D.new()
	socket.name = "RightHandItem"
	socket.bone_name = "hand_item.R"
	skeleton.add_child(socket)
	_soap_in_hand = part(BoxMesh.new(), Tyler.SOAP_COLOR, Vector3.ZERO)
	(_soap_in_hand.mesh as BoxMesh).size = Vector3(0.16, 0.07, 0.11)
	_soap_in_hand.visible = false
	socket.add_child(_soap_in_hand)
	return visual


## Сразу в стойку: у героя-витрины в меню обработка выключена, и сам клип не пошёл бы.
func start() -> void:
	_play_visual(&"idle")
	_animation.seek(0.0, true)


func set_soap_visible(shown: bool) -> void:
	if _soap_in_hand != null:
		_soap_in_hand.visible = shown


## Бег или стойка — по скорости; удар и бросок доигрываются до конца (зовёт Tyler._process).
func animate(_delta: float) -> void:
	if _animation == null or hero.is_dead:
		return
	match _animation.current_animation:
		&"attack":
			if not hero.is_attacking():
				_play_locomotion()
		&"cast":
			pass
		_:
			_play_locomotion()


## Удар правой: кулак доходит до цели как раз в момент attack_point.
func play_attack() -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"attack", ATTACK_HIT_TIME / maxf(hero.get_attack_point_time(), 0.001), true)


func play_cast() -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"cast", 1.0, true)


## Hero прячет модель сразу — показываем, пока играет падение.
func on_death() -> void:
	if _animation != null:
		hero._visual.show()
		_play_visual(&"death")


func on_respawned() -> void:
	_animation.stop()
	_play_visual(&"idle")


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death" and hero.is_dead:
		hero._visual.hide()


func _play_locomotion() -> void:
	if hero.is_walking():
		_play_visual(&"run")
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / RUN_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, ANIMATION_BLEND, speed)


## Простая деталь из примитива со своим матовым материалом (мыло, шашки, бутылка).
static func part(mesh: PrimitiveMesh, color: Color, at: Vector3) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	return instance
