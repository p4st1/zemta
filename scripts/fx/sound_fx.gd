class_name SoundFx
extends RefCounted
## Звуки в мире: слышно то, что рядом с центром экрана, и с нужной стороны.
##
## Уши стоят над точкой, куда смотрит камера (CameraRig, LISTENER_HEIGHT), поэтому
## громкость зависит от расстояния по карте, а не от приближения камеры.
##
##   SoundFx.play(unit, stream)          — один раз, звук едет вместе с юнитом;
##   SoundFx.play_at(node, point, stream) — один раз в точке мира (не двигается);
##   SoundFx.play_loop(unit, stream)     — петля на своём проигрывателе (вернёт его);
##   SoundFx.fade_out(player, time)      — плавно убрать петлю и удалить проигрыватель;
##   SoundFx.variants([a, b, c])         — один звук из нескольких вариантов, без повтора подряд.

## На таком расстоянии звук звучит в полную громкость, дальше — тише.
const UNIT_SIZE := 14.0
## Дальше этого — тишина (за краем экрана при обычном приближении).
const MAX_DISTANCE := 55.0


static func play(unit: Node3D, stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if unit == null or stream == null or not unit.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, pitch)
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


static func play_loop(unit: Node3D, stream: AudioStream, volume_db := 0.0) -> AudioStreamPlayer3D:
	if unit == null or stream == null or not unit.is_inside_tree():
		return null
	var player := _make_player(stream, volume_db, 1.0)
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


static func _make_player(stream: AudioStream, volume_db: float, pitch: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = UNIT_SIZE
	player.max_distance = MAX_DISTANCE
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	player.position.y = 1.0
	return player
