class_name CharacterModel
extends Node3D
## A creature's whole physical presence, authored as one scene.
##
## The Unit is the ACTOR — stats, skills, abilities, AI, turn state. This
## is the BODY: the mesh it wears, the skeleton under it, the library it
## animates from, the ring at its feet, and the points on it other systems
## need to aim at. (Its area-target outline is drawn by its own meshes: UnitOutline.)
##
## The test for whether something belongs here is simple: **would it be
## wrong for a different creature?** The ring is sized to one body's
## footprint, so it belongs here. Clip names are facts about one
## animation library, so they belong here. UnitAnimator's sequencing —
## phases, interruption, advance — is identical for every creature, so it
## stays on the Unit and merely reads what it is given.
##
## Nothing gameplay-facing goes in here. No stats, no abilities, no AI, no
## state a rule would read. If a field would ever be consulted by a rule
## rather than by a renderer, it belongs on UnitDefinition or Unit. "All
## the visuals" is exactly the kind of scope that grows into a god-scene,
## and the line has to be held deliberately.
##
## WHY A SCENE AND NOT COMPUTED. An earlier design built the body from
## numbers at spawn — a capsule sized from radius and height. That cannot
## express a creature that is not capsule-shaped, and it cannot be checked
## by eye. Authoring it means opening the scene and looking at it, which
## is the only way to know a body is right.
##
## This is also how the reference games do it. A BG3 character carries a
## single CharacterVisualResourceID pointing at a bundle that owns the
## meshes and the skeleton, with animation bound through that skeleton
## rather than through the character — and its BOUNDS live with the visual
## too, which is the argument for size ending up here in a later pass.
##
## Adopted by Unit._enter_tree() when a UnitDefinition names one. Units
## whose definition names nothing keep whatever body their scene was
## authored with, so nothing changes until a definition opts in.

## The library this body animates from. May legitimately hold no clips at
## all — a whitebox body is exactly that — which UnitAnimator now handles
## rather than stalling on (see its _advance_to_next_phase).
@export var animation_player: AnimationPlayer

@export_group("Clip Names")
## Empty means "this body has no such clip", which is a supported answer
## and not a mistake: it plays nothing and the sequence moves on. Only a
## name that is given and cannot be found is worth a warning.
@export var idle_animation: String = ""
@export var walk_animation: String = ""
@export var hit_animation: String = ""
@export var death_animation: String = ""

@export_group("Motions")
## What this body does for each motion key that abilities, attack rows,
## weapons and statuses name (see MotionSet). Null means it has no motions
## at all: every action still runs, with nothing played.
@export var motions: MotionSet

@export_group("Locomotion")
## How this body walks a route (LocomotionSet, driven by UnitLocomotion):
## its idle, walk and jog loops, starts, stops and turns, each moving the
## unit by the ground it covers. Its clips must be on the body's player.
## Null walks the walk_animation at move_speed, as before.
@export var locomotion: LocomotionSet


## The clip this body stands in: its LocomotionSet's idle, else
## idle_animation. Gameplay, stand-ins and cutscene beats all ask here, so a
## cutscene stands the way play does.
func standing_clip() -> String:
	if locomotion and locomotion.idle:
		return String(locomotion.idle.clip)
	return idle_animation


## The loop a cutscene walks this body on (WalkToBeat, WalkPathBeat): its
## LocomotionSet's jog, else its walk, else walk_animation.
func walking_clip() -> String:
	if locomotion:
		for clip: LocomotionClip in [locomotion.jog, locomotion.walk]:
			if clip:
				return String(clip.clip)
	return walk_animation

@export_group("Flight Animation")
## While the unit is in the air these stand in for idle and walk; empty
## means the ground clip plays in the air too. Takeoff plays as the unit
## lifts off and land as it touches down, each then resting on whichever
## idle is current.
@export var fly_idle_animation: String = ""
@export var fly_move_animation: String = ""
@export var takeoff_animation: String = ""
@export var land_animation: String = ""
## Over into the lean of fly_move_animation, and out of it again, for a body
## that flies by them (FlightDriver reads its pace off their markers). Empty
## flies at full speed from the first tick.
##
## The takeoff's "liftoff" marker is when the unit starts to climb, the
## landing's "touchdown" when the feet meet the ground; without them the
## climb waits as long as the ability says and the landing plays on the
## ground.
@export var fly_start_animation: String = ""
@export var fly_stop_animation: String = ""

@export_group("Ladder Animation")
## A climbing loop, in place, with the height a cycle climbs in its
## "rise" metadata and its rung spacing in "rung"; the hands and feet are
## held on the rungs by LadderGrip. Empty means walking on the rungs.
@export var climb_animation: String = ""
## The same down a ladder. A body without the clip climbs down with
## climb_animation backwards. Every body shares the Ladder library's, so
## this names it by default.
@export var climb_down_animation: String = "Ladder/Climb_Down"
## Off the top onto the landing, and on from it, in place over the last
## Ladder.over_rungs() rungs and the step off, the unit going over the
## edge in UnitMovement.climb_over_seconds. Empty means
## the climbing loop and the walk there instead.
@export var climb_off_animation: String = ""
@export var climb_on_animation: String = ""
## On at the foot, from the ground beside the ladder up onto its rungs,
## and off there, in place over the mount's leg
## (Ladder.climb_waypoints), the unit taking UnitMovement.climb_mount_seconds over it. A body
## without the clip climbs from the foot. Every body shares the Ladder
## library's, so these name it by default.
@export var climb_mount_animation: String = "Ladder/Climb_Mount"
@export var climb_dismount_animation: String = "Ladder/Climb_Dismount"

@export_group("Death")
## How this body falls when it dies (Corpse): one profile per rig, so every
## body on the shared humanoid rig names data/ragdolls/humanoid.tres. Null
## means it plays death_animation and lies however that leaves it.
@export var ragdoll: RagdollProfile

@export_group("Presentation")
## The ring at the feet. Belongs to the body because it has to match the
## body's footprint: at runtime UnitSelection reads the ring's radius from
## this mesh, then clears it and projects a decal ring onto the ground in
## its place, so the mesh is only ever seen in the editor.
@export var highlight_mesh: MeshInstance3D
## What moves this body's face, if its face moves at all: blinks, holds an
## expression, mouths its lines. Null for a body with no face shapes, which
## is every body but the Character Creator humans.
@export var face: FaceDriver

@export_group("Extent")
## What the NAVIGATION grid is told this body is. The C++ reads radius and
## avoidance_margin off the Unit by duck-typing and sweeps clearance across
## every Y-layer `height` spans, so these three numbers are the whole of
## what makes a dragon path like a dragon:
##
##     clearance      = radius + avoidance_margin
##     vertical_cells = ceil(height / CELL_SIZE)
##
## They live on the BODY, beside the shape they approximate, so they can be
## checked by eye against it rather than guessed in a resource file. That
## is also where BG3 keeps them — Bounds Min/Max sit in the VisualBank, not
## in the character's stats.
##
## DEFAULTS REPRODUCE THE PROJECT'S EXISTING NUMBERS, and avoidance_margin
## is the one to be careful with: unit.gd declares 0.15, but unit.tscn has
## always overridden it to 0.25, so 0.25 is what every unit has actually
## been navigating with. A body declaring the script default would quietly
## re-tune the movement of all 32 demons.
@export var radius: float = 0.25
@export var avoidance_margin: float = 0.25
@export var height: float = 2.0
## The Size Modifier this body was built at (see SizeModifier). A unit of
## another SM wears it scaled by the difference, extent and all: a man-sized
## body on a dragon (SM +2) is worn two and a half times over, while a body
## modelled at a dragon's true size says 2 here and is worn as it is.
@export var authored_size_modifier: int = 0

## The body's PHYSICAL shape, authored here and copied onto the Unit's own
## direct-child CollisionShape3D at spawn.
##
## It cannot do the collision from in here, and that is not a workaround —
## Godot ignores nested shapes outright: "Indirect child nodes will be
## ignored and won't be used as collision shapes." Silently, with no error.
## So this node is a TEMPLATE. It exists in the model scene because that is
## the only place it can be positioned against the mesh by eye, which is
## the entire argument for authoring a body instead of computing one.
##
## The editor will show a configuration warning on it for not being under a
## CollisionObject3D. That warning is correct and expected; the node is
## deliberately inert here.
##
## Null is allowed: a body that declares no shape leaves the Unit's own
## authored one alone.
##
## It must fit inside the column the navigation grid keeps clear (radius
## + avoidance_margin wide, height tall): a collider poking past it is a
## body the planner routes as if it weren't there, and walking into a
## wall with it is how a dragon bounced off every corner.
@export var collision_shape: CollisionShape3D

## What of the body sticks out of that column and can still be hit: a
## tail, a long neck. Capsules (or spheres) placed against the mesh, read
## live by UnitBody, so they turn and grow with the body. Inert like the
## collision template - nothing collides with them, rules measure them.
## A humanoid needs none: its column is its body.
@export var hit_shapes: Array[CollisionShape3D] = []

## Named points on this body that other systems aim at.
##
## Before this there was one, found by string search from a single caller,
## with everything else guessing from a constant. Eye height in particular
## was declared in FIVE places — LineOfSight's default parameter,
## AreaTargeting's own export, DetectionManager's constant, and two
## indicator offsets, one of which carries a comment explaining that it has
## to match the first. All of them said 1.5, for every creature.
##
## A dragon does not see from 1.5 m, and no formula gets a dragon and a
## pixie right at once. Naming the points and letting the body place them
## is the only thing that does.
##
## MUZZLE is not declared on the body: it is the Muzzle marker on the held
## weapon's scene, where a shot leaves the gun, and the hand when nothing
## held has one.
##
## OFF_HAND is the other hand, the one a spell is cast from when the
## pose throws that arm out (Spell_Simple_Shoot reaches with the left
## while the right keeps the weapon). Appended last: abilities store the
## enum as a number.
##
## MOUTH is where a breath leaves the body (ConeTargeting). Undeclared, it
## is the chest: a humanoid's cone already came from there.
enum Anchor { HEAD, EYE, CHEST, GROUND, HAND, MUZZLE, OFF_HAND, MOUTH }

@export_group("Anchors")
## Where a camera frames the face, and where floating UI belongs.
@export var head_anchor: Node3D
## Where this body SEES from, and where its shots originate.
@export var eye_anchor: Node3D
## Centre of mass — targeting, impacts, body-centred effects.
@export var chest_anchor: Node3D
## The feet. Selection rings, decals, anything that sits on the floor.
@export var ground_anchor: Node3D
## The casting hand - where a spell leaves the body. Put it on a
## BoneAttachment3D so it follows the hand through the cast; read at the
## moment of release, it is wherever the animation has put the hand.
@export var hand_anchor: Node3D
## The other hand, likewise on a BoneAttachment3D. Null falls back to
## the off-hand grip, which already rides that hand.
@export var off_hand_anchor: Node3D
## Where a breath leaves the body: in front of the mouth as it is when it
## breathes (the breath clip's release pose). A plain child of the model,
## not a BoneAttachment3D: the cone is decided at the cast, shown at the
## release, and previewed before either, so it must not move with the
## pose, or the three would disagree. Null falls back to the chest.
@export var mouth_anchor: Node3D
## The same, for a body that breathes differently in the air: used while
## `aloft`, the flag that also picks the air clips, so the two can't
## disagree. Null uses mouth_anchor in the air too.
@export var mouth_anchor_aloft: Node3D
## Where a held weapon sits in each hand, on a BoneAttachment3D so it
## follows the hand. Oriented so a weapon scene's +Y leaves the thumb
## side of the fist and +Z faces the way the knuckles do (WeaponData.
## model_scene). Null means this body holds nothing in that hand - a
## demon's claws are part of its body.
##
## Every anchor, grip and sheath here left unset is built at load from the
## body's socket profile (socket_profile), on its own landmarks; one set by
## hand overrules the profile's.
@export var main_hand_grip: Node3D
@export var off_hand_grip: Node3D

## Where an equipped weapon that is NOT in hand is carried (UnitWeapons):
## two across the back, one on each hip. Each is a frame, not a fit: its
## origin sits on the body's surface, +X points straight away from the
## body, +Y the way a carried item's handle end points (up and over the
## shoulder, up out of the belt). UnitWeapons lays the item flat along
## it. Null builds the socket from the socket profile; a body that holds
## nothing (no grips) carries nothing.
enum SheathSocket { BACK_A, BACK_B, HIP_MAIN, HIP_OFF }

@export_group("Sheaths")
@export var back_sheath_a: Node3D
@export var back_sheath_b: Node3D
@export var hip_sheath_main: Node3D
@export var hip_sheath_off: Node3D

@export_group("Sockets")
## Where this kind of body's grips, casting hand, head and sheaths are, by
## its landmarks (SocketProfile), built at load for every export above left
## unset. Null takes the humanoid profile when the skeleton has every bone
## it names (every rig retargeted to Godot's humanoid profile), and nothing
## otherwise; an empty profile opts a humanoid out.
@export var socket_profile: SocketProfile

const HUMANOID_SOCKETS: String = "res://data/sockets/humanoid.tres"
## How near a vertex must be to a sheath's outward line to count as the
## skin it is slid onto (SocketSpec.onto_surface).
const SURFACE_REACH: float = 0.05

@export_group("Gaze")
## The bone modifier that turns this body's head toward what it is looking
## at. Optional, and null is a real answer meaning "this body does not
## track anything" — a floating orb has no neck to turn.
##
## DECLARE ONE for any body whose rig is not a Godot humanoid. bone_name
## and forward_axis are per-rig facts: the bone may not be called "Head",
## and a body's head can face down any axis its artist chose. The fallback
## below guesses both, and a guess is exactly what anchor_position's own
## header warns against for the same reason.
@export var look_at_modifier: LookAtModifier3D

## What the fallback drives, when the body has not declared a modifier and
## has no socket profile to name its gaze bone. The standard name in
## Godot's humanoid bone profile.
const FALLBACK_GAZE_BONE: StringName = &"Head"
## How long the head takes to come around. Handled by the modifier itself
## rather than by a Tween here.
const GAZE_TURN_SECONDS: float = 0.25
## How far the head may turn before it stops following.
##
## LookAtModifier3D enables no limit by default — use_angle_limitation is
## off, and turning it on alone changes nothing because both limit angles
## sit at 2*PI. Left that way, someone speaking from behind rotates a head
## the full way round. It never shows in a two-person conversation where
## the participants face each other, which is exactly why it would ship.
##
## A neck manages roughly 70 degrees of yaw and 45 of pitch before the
## shoulders have to help. Past that the gaze simply stops following,
## which reads as "they cannot see you" rather than as an owl.
const GAZE_YAW_LIMIT_DEGREES: float = 70.0
const GAZE_PITCH_LIMIT_DEGREES: float = 45.0

## A named instant in a clip, from a Call Method key on the clip's
## method track calling release() or impact() below (track path ".." from
## an AnimationPlayer under the imported body). The moment is a fact
## about the motion — the frame the hand comes forward — so it lives in
## the clip; what it MEANS is UnitAnimator's business, which relays it to
## the ability under way. Nothing here knows about abilities.
signal moment(name: StringName)

## Whether the body is off the ground, as UnitAnimator keeps it (took_off
## to touched_down). Parts that look different in the air follow it -
## WingRig folds its wings on the ground and spreads them aloft.
signal aloft_changed(aloft: bool)

var aloft: bool = false:
	set(value):
		if value == aloft:
			return
		aloft = value
		aloft_changed.emit(value)

var _gaze_modifier: LookAtModifier3D = null
var _gaze_release: Tween = null
var _gaze_resolved: bool = false
var _gaze_point: Node3D = null


## Method-track target: the cast lets go here (the projectile leaves).
func release() -> void:
	moment.emit(&"release")


## Method-track target: the blow connects, the feet leave the ground.
func impact() -> void:
	moment.emit(&"impact")


## The AnimationPlayer to drive, falling back to a search when the export
## is unset.
##
## The fallback exists because the common case is a model built around an
## imported .glb, which brings its own AnimationPlayer at a path the
## author did not choose. Requiring the reference to be wired by hand
## would make every new body a two-step job for no benefit.
func resolve_animation_player() -> AnimationPlayer:
	if is_instance_valid(animation_player):
		return animation_player
	return _find_animation_player(self)


func _find_animation_player(node: Node) -> AnimationPlayer:
	for child in node.get_children():
		if child is AnimationPlayer:
			return child
		var deeper: AnimationPlayer = _find_animation_player(child)
		if deeper:
			return deeper
	return null


## A named point on this body, in world space.
##
## Falls back to a proportion of `height` when the body has not declared
## one, and THOSE PROPORTIONS ARE NOT ARBITRARY: at the project's standing
## height of 2.0 they reproduce the exact constants the game already used —
## 1.7 for the face (the old FaceAnchor, and the old `height * 0.85`), and
## 1.5 for the eye (LineOfSight's long-standing default). A body that
## declares nothing therefore behaves precisely as it did.
##
## The fallback is a floor, not the plan. It is right for a humanoid and
## wrong for anything else, which is the whole reason a body gets to
## overrule it by placing a node where the point actually is.
func anchor_position(kind: Anchor) -> Vector3:
	var declared: Node3D = _declared(kind)
	if is_instance_valid(declared):
		return declared.global_position
	# height is as authored; the body may be worn scaled (Unit._wear_size).
	return global_position + Vector3(0.0, height * global_basis.get_scale().y * _fallback_ratio(kind), 0.0)


func _declared_mouth() -> Node3D:
	if aloft and is_instance_valid(mouth_anchor_aloft):
		return mouth_anchor_aloft
	return mouth_anchor if is_instance_valid(mouth_anchor) else chest_anchor


func _declared(kind: Anchor) -> Node3D:
	match kind:
		Anchor.HEAD: return head_anchor
		Anchor.EYE: return eye_anchor
		Anchor.CHEST: return chest_anchor
		Anchor.GROUND: return ground_anchor
		Anchor.HAND: return hand_anchor
		Anchor.MUZZLE: return _held_muzzle()
		Anchor.OFF_HAND: return off_hand_anchor if is_instance_valid(off_hand_anchor) else off_hand_grip
		Anchor.MOUTH: return _declared_mouth()
	return null


# Held weapons are added at runtime, so they have no owner to find by.
func _held_muzzle() -> Node3D:
	for grip: Node3D in [main_hand_grip, off_hand_grip]:
		if is_instance_valid(grip):
			var muzzle := grip.find_child("Muzzle", true, false) as Node3D
			if muzzle:
				return muzzle
	return hand_anchor


## The frame a weapon not in hand is carried on, or null: a body without
## grips carries nothing, as it holds nothing.
func sheath_socket(which: SheathSocket) -> Node3D:
	if not is_instance_valid(main_hand_grip) and not is_instance_valid(off_hand_grip):
		return null
	var declared: Node3D = _declared_sheath(which)
	return declared if is_instance_valid(declared) else null


func _declared_sheath(which: SheathSocket) -> Node3D:
	match which:
		SheathSocket.BACK_A: return back_sheath_a
		SheathSocket.BACK_B: return back_sheath_b
		SheathSocket.HIP_MAIN: return hip_sheath_main
		SheathSocket.HIP_OFF: return hip_sheath_off
	return null


func _fallback_ratio(kind: Anchor) -> float:
	match kind:
		Anchor.HEAD: return 0.85   # 1.70 at height 2.0 — the old FaceAnchor
		Anchor.EYE: return 0.75    # 1.50 at height 2.0 — the old eye_height
		Anchor.CHEST: return 0.55
		Anchor.GROUND: return 0.0
		Anchor.HAND: return 0.55   # no hand declared: the chest
		Anchor.MUZZLE: return 0.55
		Anchor.OFF_HAND: return 0.55
		Anchor.MOUTH: return 0.55   # no mouth declared: the chest
	return 0.0


## Turn this body's head toward `target`. Returns whether it could.
##
## False is normal, not an error: a body with no rig, no Head bone and no
## declared modifier simply does not track, and every caller is expected to
## carry on without it. That is the whole degradation story — no warning,
## no fallback rotation applied to the root, nothing that would make a
## bodyless unit spin.
func gaze_at(target: Node3D) -> bool:
	var modifier: LookAtModifier3D = _resolve_gaze_modifier()
	if modifier == null or not is_instance_valid(target):
		return false
	if _gaze_release:
		_gaze_release.kill()
		_gaze_release = null
	modifier.target_node = modifier.get_path_to(target)
	modifier.influence = 1.0
	return true


## Whether the head is turned to `target` now, and not on its way back.
func is_gazing_at(target: Node3D) -> bool:
	if not is_instance_valid(_gaze_modifier) or not is_instance_valid(target):
		return false
	if _gaze_release and _gaze_release.is_valid() or _gaze_modifier.influence <= 0.0:
		return false
	return _gaze_modifier.get_node_or_null(_gaze_modifier.target_node) == target


## Release the head back to whatever the animation is doing, at once or
## eased over ease_seconds.
##
## At once snaps a body holding a strong turn: fine when the camera cuts
## away on the same frame, as it does when a conversation ends. A gaze
## that ends while the shot holds (Fire Breath's) eases instead.
func stop_gazing(ease_seconds: float = 0.0) -> void:
	if not is_instance_valid(_gaze_modifier):
		return
	if _gaze_release:
		_gaze_release.kill()
		_gaze_release = null
	if ease_seconds <= 0.0:
		_gaze_modifier.influence = 0.0
		return
	_gaze_release = create_tween()
	_gaze_release.tween_property(_gaze_modifier, "influence", 0.0, ease_seconds)


## The node OTHER bodies should aim at to look this one in the face.
##
## A Node3D rather than a position, because LookAtModifier3D tracks a node
## and re-reads it every frame — which is what lets a gaze follow someone
## who is walking. Prefers the declared head anchor; otherwise places a
## marker at the same fallback proportion anchor_position uses, so the two
## can never disagree about where a face is.
func gaze_point() -> Node3D:
	if is_instance_valid(head_anchor):
		return head_anchor
	if is_instance_valid(_gaze_point):
		return _gaze_point
	_gaze_point = Marker3D.new()
	_gaze_point.name = "GazePoint"
	add_child(_gaze_point)
	_gaze_point.position = Vector3(0.0, height * _fallback_ratio(Anchor.HEAD), 0.0)
	return _gaze_point


## Resolved once and cached, including the null answer — a body with no
## skeleton must not re-walk its whole subtree on every line of dialogue.
func _resolve_gaze_modifier() -> LookAtModifier3D:
	if _gaze_resolved:
		return _gaze_modifier
	_gaze_resolved = true
	if is_instance_valid(look_at_modifier):
		_gaze_modifier = look_at_modifier
	else:
		_gaze_modifier = _build_fallback_gaze()
	return _gaze_modifier


## Built at runtime rather than authored, and never saved to the scene.
##
## A SkeletonModifier3D has to be a child of the Skeleton3D it drives, so
## this cannot live on CharacterModel itself — and adding it here rather
## than in every model scene is what makes the capability arrive for free
## on bodies nobody has hand-edited. Same standing as anchor_position's
## proportions: right for a humanoid, wrong for anything else, and
## overruled by declaring a real modifier.
func _build_fallback_gaze() -> LookAtModifier3D:
	var skeleton: Skeleton3D = _find_skeleton(self)
	var gaze_bone: StringName = _gaze_bone(skeleton)
	if skeleton == null or skeleton.find_bone(gaze_bone) == -1:
		return null
	var made := LookAtModifier3D.new()
	made.name = "FallbackGaze"
	skeleton.add_child(made)
	# THE BONE INDEX, NOT THE NAME — defensively, not as a bug fix.
	#
	# A SkeletonModifier3D resolves bone_name through get_skeleton(), and
	# get_skeleton() is null until the modifier's own tree entry has been
	# processed. When the skeleton is ALREADY in the tree, as it is here,
	# add_child() fires that synchronously and bone_name resolves fine —
	# measured, not assumed. It comes back -1 only when the skeleton is
	# itself still entering, which this path never does.
	#
	# The index is nonetheless what gets assigned, because it cannot depend
	# on that timing at all and it is already in hand from the guard above.
	made.bone = skeleton.find_bone(gaze_bone)
	made.duration = GAZE_TURN_SECONDS
	# primary is yaw (rotation about Y, the modifier's own default) and
	# secondary is pitch. symmetry_limitation is already true, so one angle
	# covers turning both ways.
	made.use_angle_limitation = true
	made.primary_limit_angle = deg_to_rad(GAZE_YAW_LIMIT_DEGREES)
	made.secondary_limit_angle = deg_to_rad(GAZE_PITCH_LIMIT_DEGREES)
	# Inert until something actually asks for a gaze.
	made.influence = 0.0
	return made


## A BoneAttachment3D saved in a scene stores its bone's index as well as
## its name, and the index wins on load. A rebake that reorders the bones
## (the mixamo rig, 2ad89156) then puts every grip and anchor on some
## other bone. The name is the contract, so each attachment is bound again
## by it here. Then the sockets the body leaves unset are built.
func _ready() -> void:
	var skeleton: Skeleton3D = _find_skeleton(self)
	if skeleton == null:
		return
	for attachment: BoneAttachment3D in skeleton.find_children("*", "BoneAttachment3D", false, false):
		var bone: int = skeleton.find_bone(attachment.bone_name)
		if bone != -1 and bone != attachment.bone_idx:
			attachment.bone_idx = bone
	_build_sockets(skeleton)


## Bounced light (SDFGI) builds its picture of the area from everything that
## is not told to stay out, and only looks again when the camera moves on: a
## body left in it would stand there after walking away. It still takes the
## light. For anything a body gains later, too.
static func leave_out_of_bounce(root: Node) -> void:
	for part: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if root is GeometryInstance3D:
		(root as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## The profile this body builds from: its own, else the humanoid one when
## it fits, else none.
func _profile(skeleton: Skeleton3D) -> SocketProfile:
	if socket_profile:
		return socket_profile
	if skeleton == null:
		return null
	var humanoid := load(HUMANOID_SOCKETS) as SocketProfile
	return humanoid if humanoid and humanoid.fits(skeleton) else null


func _gaze_bone(skeleton: Skeleton3D) -> StringName:
	var profile: SocketProfile = _profile(skeleton)
	return profile.gaze_bone if profile and profile.gaze_bone != &"" else FALLBACK_GAZE_BONE


## Each socket the profile names whose export is unset: a BoneAttachment3D
## on its bone, with the socket under it placed so that at rest it sits
## exactly on the spec's frame. Built at runtime and never saved, like the
## fallback gaze. A copy of the body (StandIn) takes them along, and its
## exports with them, so it builds none of its own.
func _build_sockets(skeleton: Skeleton3D) -> void:
	var profile: SocketProfile = _profile(skeleton)
	if profile == null:
		return
	for spec: SocketSpec in profile.sockets:
		if not spec.socket in self or is_instance_valid(get(spec.socket)):
			continue
		var placed: Dictionary = spec.place(skeleton)
		if placed.is_empty():
			continue
		var bone: int = placed["bone"]
		# Read before a new bone is added: its own global rest is not worked out yet.
		var rest: Transform3D = skeleton.get_bone_global_rest(bone)
		if spec.own_bone != &"":
			bone = _own_bone(skeleton, spec.own_bone, bone)
		var wanted: Transform3D = placed["wanted"]
		if spec.onto_surface:
			wanted.origin = _onto_surface(skeleton, wanted)
		var attachment := BoneAttachment3D.new()
		attachment.name = String(spec.socket).to_pascal_case()
		skeleton.add_child(attachment)
		attachment.bone_name = skeleton.get_bone_name(bone)
		var socket := Node3D.new()
		socket.name = "Socket"
		attachment.add_child(socket)
		socket.transform = rest.affine_inverse() * wanted
		set(spec.socket, socket)


## The socket's own bone (SocketSpec.own_bone), resting on `under`.
func _own_bone(skeleton: Skeleton3D, bone_name: StringName, under: int) -> int:
	var bone: int = skeleton.find_bone(bone_name)
	if bone == -1:
		bone = skeleton.add_bone(bone_name)
		skeleton.set_bone_parent(bone, under)
		skeleton.set_bone_rest(bone, Transform3D.IDENTITY)
		skeleton.reset_bone_pose(bone)
	return bone


## Where the socket's outward line (+X) leaves the body's skin at rest: the
## outermost vertex within SURFACE_REACH of the line, of every mesh this
## skeleton skins. Where none is near (a body with no mesh), it stays put.
func _onto_surface(skeleton: Skeleton3D, wanted: Transform3D) -> Vector3:
	var out: Vector3 = wanted.basis.x.normalized()
	var best: float = -INF
	for vertices: PackedVector3Array in _skin_at_rest(skeleton):
		for v: Vector3 in vertices:
			var rel: Vector3 = v - wanted.origin
			var along: float = rel.dot(out)
			if along > best and (rel - out * along).length_squared() < SURFACE_REACH * SURFACE_REACH:
				best = along
	return wanted.origin if best == -INF else wanted.origin + out * best


## Mesh -> its vertices in skeleton space at rest, for every body sharing
## the mesh: read once, not per unit.
static var _rest_skin: Dictionary = {}


## The vertices of every mesh skinned to `skeleton`, in skeleton space at
## rest. A skinned vertex is drawn at bone pose * bind pose * vertex, so at
## rest it is any bone's rest * its bind * vertex: the mesh instance's own
## transform plays no part.
func _skin_at_rest(skeleton: Skeleton3D) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	for mesh_instance: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mesh_instance.mesh
		var skin: Skin = mesh_instance.skin
		if mesh == null or skin == null or skin.get_bind_count() == 0 or mesh_instance.get_node_or_null(mesh_instance.skeleton) != skeleton:
			continue
		var key: int = mesh.get_instance_id()
		if not _rest_skin.has(key):
			var bind_bone: int = skin.get_bind_bone(0)
			if bind_bone == -1:
				bind_bone = skeleton.find_bone(skin.get_bind_name(0))
			if bind_bone == -1:
				continue
			var to_skeleton: Transform3D = skeleton.get_bone_global_rest(bind_bone) * skin.get_bind_pose(0)
			var vertices := PackedVector3Array()
			for surface in mesh.get_surface_count():
				vertices.append_array(to_skeleton * (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
			_rest_skin[key] = vertices
		found.append(_rest_skin[key])
	return found


func _find_skeleton(node: Node) -> Skeleton3D:
	for child in node.get_children():
		if child is Skeleton3D:
			return child
		var deeper: Skeleton3D = _find_skeleton(child)
		if deeper:
			return deeper
	return null
