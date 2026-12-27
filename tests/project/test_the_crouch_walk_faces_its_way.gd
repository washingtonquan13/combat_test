extends AiTestCase
## The game moves a unit along its facing, so a walk's planted feet only
## stay put if the clip's root faces the way the take goes. Mixamo's old
## crouch walk's hips are turned 45 deg off its way; a root faced by them
## skated every planted foot ~0.5 m sideways (land_mixamo.gd "straight").


func run() -> void:
	var set: LocomotionSet = load("res://data/locomotion/humanoid.tres")
	for clip: LocomotionClip in [set.walk, set.run, set.sneak.walk]:
		var a: Vector3 = clip.root_positions[0]
		var b: Vector3 = clip.root_positions[clip.root_positions.size() - 1]
		var goes: float = atan2(b.x - a.x, b.z - a.z)
		var worst: float = 0.0
		for yaw in clip.root_yaws:
			worst = maxf(worst, absf(angle_difference(yaw, goes)))
		check("%s's root faces the way it goes" % clip.clip, worst < deg_to_rad(3.0),
			"%.1f deg off" % rad_to_deg(worst))
