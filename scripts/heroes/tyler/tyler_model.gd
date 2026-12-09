class_name TylerModel
extends HeroModel
## Внешний вид Тайлера: модель assets/heroes/tyler/tyler.glb (собирается
## tools/blender/tyler_import.py) со скелетом и клипами idle, run, attack, cast, death.
## Мыло, пока оно есть, — в правом кулаке (сокет hand_item.R).
## Только картинка: что происходит в игре, решает Tyler.

const MODEL := preload("res://assets/heroes/tyler/tyler.glb")
## Момент удара в клипе attack (кадр 7 из 30 в секунду): подгоняется под attack_point.
const ATTACK_HIT_TIME := 7.0 / 30.0

var _soap_in_hand: MeshInstance3D = null


func _init(p_hero: Tyler) -> void:
	super(p_hero)
	blend_time = 0.14
	move_clip = &"run"
	move_reference_speed = 1.75


func build() -> Node3D:
	var visual := Node3D.new()
	visual.add_child(_load_body(MODEL, "Body", [&"idle", &"run"]))
	# Кусок мыла в правом кулаке, пока его не бросили.
	_soap_in_hand = part(BoxMesh.new(), Tyler.SOAP_COLOR, Vector3.ZERO)
	(_soap_in_hand.mesh as BoxMesh).size = Vector3(0.16, 0.07, 0.11)
	_soap_in_hand.visible = false
	_socket(&"hand_item.R", "RightHandItem").add_child(_soap_in_hand)
	return visual


func set_soap_visible(shown: bool) -> void:
	if _soap_in_hand != null:
		_soap_in_hand.visible = shown


## Бег или стойка — по скорости; удар и бросок доигрываются до конца.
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
func play_attack(_target: Unit) -> void:
	if _animation != null and not hero.is_dead:
		_play_strike(&"attack", ATTACK_HIT_TIME)


func play_cast(_ability: Ability) -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"cast", 1.0, true)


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
