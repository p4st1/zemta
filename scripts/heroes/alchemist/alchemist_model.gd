class_name AlchemistModel
extends HeroModel
## Внешний вид Алхимика: модель assets/heroes/alchemist/alchemist.glb (риг —
## tools/blender/rig_hero.py) со скелетом и клипами idle, run, attack, cast, death
## (ещё walk с видео и rom — в игре пока не нужны: walk идёт 0.5 м/с, герой — 3.05).
## Только картинка: что происходит в игре, решает Alchemist.

const MODEL := preload("res://assets/heroes/alchemist/alchemist.glb")
## Момент удара в клипе attack (кадр 7 из 30 в секунду): подгоняется под attack_point.
const ATTACK_HIT_TIME := 7.0 / 30.0


func _init(p_hero: Alchemist) -> void:
	super(p_hero)
	blend_time = 0.14
	move_clip = &"run"
	move_reference_speed = 1.75


func build() -> Node3D:
	var visual := Node3D.new()
	visual.add_child(_load_body(MODEL, "Body", [&"idle", &"run"]))
	return visual


## Бег или стойка — по скорости; удар и каст доигрываются до конца.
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


func play_attack(_target: Unit) -> void:
	if _animation != null and not hero.is_dead:
		_play_strike(&"attack", ATTACK_HIT_TIME)


func play_cast(_ability: Ability) -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"cast", 1.0, true)
