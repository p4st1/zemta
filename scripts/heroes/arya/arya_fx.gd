class_name AryaFx
extends RefCounted
## Эффекты Арьи (только картинка; логика — в Arya):
##   dress_dagger() — снаряд атаки в виде кувыркающегося кинжала (крит — крупный и красный);
##   heal_flash()   — вспышка лечения волкодава на хозяине.


## Шарик-снаряд превращаем в кувыркающийся кинжал (усиленный — крупный и красный).
static func dress_dagger(projectile: Projectile, crit: bool) -> void:
	var sphere := projectile.get_node_or_null("Visual") as Node3D
	if sphere != null:
		sphere.visible = false
	var dagger := Node3D.new()
	var blade := AryaModel.mesh(AryaModel.box(Vector3(0.05, 0.02, 0.32)), Arya.CRIT_COLOR if crit else Arya.DAGGER_COLOR, Vector3(0, 0, -0.12), crit)
	var hilt := AryaModel.mesh(AryaModel.box(Vector3(0.12, 0.03, 0.04)), Arya.LEATHER_COLOR, Vector3(0, 0, 0.04))
	var grip := AryaModel.mesh(AryaModel.box(Vector3(0.035, 0.035, 0.12)), Arya.LEATHER_COLOR, Vector3(0, 0, 0.11))
	dagger.add_child(blade)
	dagger.add_child(hilt)
	dagger.add_child(grip)
	if crit:
		dagger.scale = Vector3.ONE * 1.7
	projectile.add_child(dagger)
	var tween := dagger.create_tween().set_loops()
	tween.tween_property(dagger, "rotation:x", -TAU, 0.25).from(0.0)


## Зелёное кольцо поднимается по хозяину, когда волкодав его лечит.
static func heal_flash(master: Hero) -> void:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.55
	mesh.outer_radius = 0.65
	ring.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.4, 1.0, 0.5, 0.8)
	material.emission_enabled = true
	material.emission = Color(0.4, 1.0, 0.5)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	master.add_child(ring)
	ring.position.y = 0.2
	var tween := ring.create_tween().set_parallel()
	tween.tween_property(ring, "position:y", 1.6, 0.6)
	tween.tween_property(ring, "scale", Vector3.ONE * 0.4, 0.6)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.6)
	tween.chain().tween_callback(ring.queue_free)
