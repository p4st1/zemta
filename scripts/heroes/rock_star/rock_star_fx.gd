class_name RockStarFx
extends RefCounted
## Эффекты способностей The Rock Star (только картинка; логика — в RockStar):
##   brain() — запасной мозг W над головой цели.


## Розовый мозг, парящий над головой.
static func brain() -> Node3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.98, 0.62, 0.72)
	material.emission_enabled = true
	material.emission = Color(0.98, 0.5, 0.65)
	material.emission_energy_multiplier = 0.4
	material.roughness = 0.6
	var brain := Node3D.new()
	brain.name = "Brain"
	brain.position.y = 2.3
	# Два полушария и несколько «извилин».
	for side in [-1.0, 1.0]:
		var half := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.17
		mesh.height = 0.3
		half.mesh = mesh
		half.material_override = material
		half.position = Vector3(side * 0.1, 0.0, 0.0)
		half.scale = Vector3(0.9, 0.85, 1.25)
		brain.add_child(half)
		for i in 3:
			var fold := MeshInstance3D.new()
			var fold_mesh := SphereMesh.new()
			fold_mesh.radius = 0.07
			fold_mesh.height = 0.14
			fold.mesh = fold_mesh
			fold.material_override = material
			fold.position = Vector3(side * 0.13, 0.11, -0.12 + i * 0.12)
			brain.add_child(fold)
	brain.ready.connect(func() -> void:
		var rest_y := brain.position.y
		var tween := brain.create_tween().set_loops()
		tween.tween_property(brain, "position:y", rest_y + 0.15, 0.6).set_trans(Tween.TRANS_SINE)
		tween.tween_property(brain, "position:y", rest_y, 0.6).set_trans(Tween.TRANS_SINE)
	)
	return brain
