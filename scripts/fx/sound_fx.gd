class_name SoundFx
extends RefCounted
## Звуки в мире: слышно то, что рядом с центром экрана, и с нужной стороны.
##
## Уши стоят над точкой, куда смотрит камера (CameraRig, LISTENER_HEIGHT), поэтому
## громкость зависит от расстояния по карте, а не от приближения камеры.
##
##   SoundFx.play(unit, stream)          — один раз, звук едет вместе с юнитом;
##   SoundFx.play_at(node, point, stream) — один раз в точке мира (не двигается);
##   SoundFx.play_following(node, stream) — летит за узлом (снарядом), а когда тот исчез —
##                                         доигрывает там, где он был;
##   SoundFx.play_near(unit, stream)     — тихий звук «из-под ног» (шаги): слышно, только
##                                         если камера прямо над юнитом;
##   SoundFx.play_loop(unit, stream)     — петля на своём проигрывателе (вернёт его);
##                                         near = true — тоже «из-под ног» (жужжание крыльев);
##   SoundFx.fade_out(player, time)      — плавно убрать петлю и удалить проигрыватель;
##   SoundFx.variants([a, b, c])         — один звук из нескольких вариантов, без повтора подряд.

## На таком расстоянии звук звучит в полную громкость, дальше — тише.
## Уши в 8 м над центром экрана: герой в центре слышен полностью, у края экрана — заметно тише.
const UNIT_SIZE := 8.0
## Дальше этого — тишина (чуть дальше края экрана при обычном приближении).
const MAX_DISTANCE := 40.0
## Звуки «из-под ног»: гаснут по квадрату расстояния. Уши висят в 8 м над центром экрана,
## поэтому даже у героя в центре такой звук тише обычного, а в паре метров от центра почти
## не слышен.
const NEAR_UNIT_SIZE := 5.0
const NEAR_MAX_DISTANCE := 20.0


static func play(unit: Node3D, stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if unit == null or stream == null or not unit.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, pitch)
	unit.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player


static func play_near(unit: Node3D, stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if unit == null or stream == null or not unit.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, pitch, true)
	unit.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player


static func play_at(any_node: Node, point: Vector3, stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if any_node == null or stream == null or not any_node.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, pitch)
	any_node.get_tree().current_scene.add_child(player)
	player.global_position = point + Vector3.UP
	player.finished.connect(player.queue_free)
	player.play()
	return player


static func play_following(node: Node3D, stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if node == null or stream == null or not node.is_inside_tree():
		return null
	var scene := node.get_tree().current_scene
	if scene == null:
		return play(node, stream, volume_db, pitch)
	var player := _make_player(stream, volume_db, pitch)
	scene.add_child(player)
	player.global_position = node.global_position
	# Положение передаёт узел-«поводок» внутри того, за кем летим: исчезнет вместе с ним.
	var leash := RemoteTransform3D.new()
	leash.update_rotation = false
	leash.update_scale = false
	node.add_child(leash)
	leash.remote_path = leash.get_path_to(player)
	# Узел может исчезнуть раньше звука — держим поводок по слабой ссылке.
	var leash_ref: WeakRef = weakref(leash)
	player.finished.connect(func() -> void:
		var still := leash_ref.get_ref() as Node
		if still != null:
			still.queue_free()
		player.queue_free())
	player.play()
	return player


static func play_loop(unit: Node3D, stream: AudioStream, volume_db := 0.0, near := false) -> AudioStreamPlayer3D:
	if unit == null or stream == null or not unit.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, 1.0, near)
	unit.add_child(player)
	player.play()
	return player


static func variants(streams: Array) -> AudioStreamRandomizer:
	var randomizer := AudioStreamRandomizer.new()
	randomizer.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	randomizer.random_pitch = 1.0
	for stream: AudioStream in streams:
		randomizer.add_stream(-1, stream)
	return randomizer


static func fade_out(player: AudioStreamPlayer3D, time: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if not player.is_inside_tree() or time <= 0.0:
		player.queue_free()
		return
	var tween := player.create_tween()
	tween.tween_property(player, "volume_db", -60.0, time)
	tween.tween_callback(player.queue_free)


static func _make_player(stream: AudioStream, volume_db: float, pitch: float, near := false) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.bus = Settings.BUS_EFFECTS
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	if near:
		player.unit_size = NEAR_UNIT_SIZE
		player.max_distance = NEAR_MAX_DISTANCE
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		player.position.y = 0.1
	else:
		player.unit_size = UNIT_SIZE
		player.max_distance = MAX_DISTANCE
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.position.y = 1.0
	return player
