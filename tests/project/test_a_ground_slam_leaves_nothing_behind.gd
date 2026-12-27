extends AiTestCase
## A ground slam plays by itself and goes, and two at once, one cut short,
## leave the camera's frame where it was.


func run() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 5, 8)
	camera.h_offset = 0.25
	add_child(camera)
	camera.make_current()
	var first := GroundSlam.at(self, Vector3.ZERO)
	await _seconds(0.05)
	var second := GroundSlam.at(self, Vector3(3, 0, 0), 2.0)
	var most := 0.0
	for i in 12:
		await get_tree().process_frame
		most = maxf(most, absf(camera.h_offset - 0.25))
	check("the view is kicked", most > 0.001, str(most))
	second.queue_free()
	await _seconds(0.6)
	check("and comes back exactly", is_equal_approx(camera.h_offset, 0.25) and is_zero_approx(camera.v_offset), "%s %s" % [camera.h_offset, camera.v_offset])
	await _seconds(GroundSlam.LIFE)
	check("the slam is gone", not is_instance_valid(first))


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout
