class_name BodyWeapons
extends RefCounted
## The equipped weapons as things on a body: held in its hands, carried on
## its back and hips. Knows a body and what is equipped, no Unit, so the
## unit in the world (UnitWeapons) and the figure on the character sheet
## (CharacterDoll) show the same weapons the same way.

## Every hand slot, in the order homes are handed out.
const SLOTS: Array[EquipSlot.Slot] = EquipSlot.HAND_SLOTS
## Where along a carried item's length, from its handle end, sits on the
## socket's origin: the middle on the back, about the guard on a hip -
## the hilt rides above the belt, the blade hangs below.
const BACK_ANCHOR: float = 0.5
const HIP_ANCHOR: float = 0.18
## Air between a carried item and the body, so it lies on the surface
## rather than in it.
const SURFACE_GAP: float = 0.01

## Hand slot -> the model instance standing in for what's in it.
var held: Dictionary = {}
## Hand slot -> the model instance carried on the body for it.
var carried: Dictionary = {}
var _worn: UnitEquipment
var _light: Callable
var _drawn: int = 0

## PackedScene -> its fitted bounds (see _fit); measured once per scene.
static var _bounds_cache: Dictionary = {}


## `light` is given every model put on the body, for its render layer and
## lights.
func _init(light: Callable) -> void:
	_light = light


## Puts what `worn` holds on `body` in place of what was shown: weapon set
## `drawn` in the hands unless `sheathed`, everything else on its sockets.
func put_on(body: CharacterModel, worn: UnitEquipment, drawn: int, sheathed: bool) -> void:
	_worn = worn
	_drawn = drawn
	clear()
	if body == null:
		return
	var homes: Dictionary = _homes(body)
	for slot in SLOTS:
		var weapon: WeaponData = _weapon_in(slot)
		if weapon == null or weapon.model_scene == null:
			continue
		if not sheathed and EquipSlot.set_of(slot) == drawn:
			_hold(body, slot, weapon)
		elif homes.has(slot) and not _gear_in(slot).conjured:
			_carry(homes[slot], slot, weapon)


## The stance motion of what's in the hands (WeaponData.stance_motion):
## a shield's if the off hand holds one, else the main hand's, else the
## off hand's (every other stance is authored for the main hand, so a
## sword with a pistol beside it stands as the sword). Only what is
## actually held counts - sheathed, or a body without grips, stands as it
## always does. The animator turns the key into this body's clip.
func stance() -> StringName:
	if _worn == null:
		return &""
	var off_item: ItemInstance = _worn.get_item(EquipSlot.hand_slot(_drawn, true))
	var shield_first: bool = off_item != null and off_item.gear_data != null and off_item.gear_data.is_shield
	for off_hand in ([true, false] if shield_first else [false, true]):
		var slot: EquipSlot.Slot = EquipSlot.hand_slot(_drawn, off_hand)
		var weapon: WeaponData = _weapon_in(slot)
		if weapon and weapon.stance_motion != &"" and is_instance_valid(held.get(slot)):
			return weapon.stance_motion
	return &""


func _hold(body: CharacterModel, slot: EquipSlot.Slot, weapon: WeaponData) -> void:
	var grip: Node3D = body.off_hand_grip if _is_off_hand(slot) != weapon.held_in_off_hand else body.main_hand_grip
	if not is_instance_valid(grip):
		return
	var model: Node3D = weapon.model_scene.instantiate()
	grip.add_child(model)
	_light.call(model)
	held[slot] = model


## home: {"socket": Node3D, "hip": bool, "lift": float}.
func _carry(home: Dictionary, slot: EquipSlot.Slot, weapon: WeaponData) -> void:
	var model: Node3D = weapon.model_scene.instantiate()
	var fit: Dictionary = _fit(weapon.model_scene, model)
	var long: Vector3 = fit["long"]
	var out: Vector3 = fit["out"]
	var center: Vector3 = fit["center"]
	var is_hip: bool = home["hip"]
	var lift: float = home["lift"]
	var socket: Node3D = home["socket"]
	var along: float = lerpf(fit["handle_end"], fit["tip_end"], HIP_ANCHOR if is_hip else BACK_ANCHOR)
	var inner: float = fit["inner"]
	# The point on the item that sits on the socket: `along` its length,
	# on its body-side face, centred across its width.
	var anchor_point: Vector3 = center + long * (along - center.dot(long)) + out * (inner - center.dot(out))
	# Socket frame: +X away from the body, +Y the handle end's way.
	var handle: Vector3 = -long
	var to_socket: Basis = Basis(out, handle, out.cross(handle)).transposed()
	model.transform = Transform3D(to_socket, Vector3(SURFACE_GAP + lift, 0.0, 0.0) - to_socket * anchor_point)
	socket.add_child(model)
	_light.call(model)
	carried[slot] = model


## Hand slot -> where its weapon is carried when it isn't in hand, for
## EVERY equipped weapon, drawn or not: each has one home for as long as
## the loadout stands, so swapping sets doesn't shuffle the rest around
## the body. Two never share a socket; the second item across the back
## lies over the first, lifted by its thickness.
func _homes(body: CharacterModel) -> Dictionary:
	var homes: Dictionary = {}
	var taken: Dictionary = {}
	var back_depth: float = 0.0
	for slot in SLOTS:
		var gear: GearItem = _gear_in(slot)
		var weapon: WeaponData = gear.weapon_data if gear else null
		# A conjured weapon is only ever seen in the hand: sheathed, the
		# spell keeps it out of sight rather than on a socket.
		if weapon == null or weapon.model_scene == null or gear.conjured:
			continue
		var main_side: bool = _is_off_hand(slot) == weapon.held_in_off_hand
		var hips: Array = [CharacterModel.SheathSocket.HIP_MAIN, CharacterModel.SheathSocket.HIP_OFF]
		if not main_side:
			hips.reverse()
		var backs: Array = [CharacterModel.SheathSocket.BACK_A, CharacterModel.SheathSocket.BACK_B]
		var order: Array = backs + hips if weapon.resolved_sheath(gear.is_shield) == WeaponData.Sheath.BACK else hips + backs
		for which: CharacterModel.SheathSocket in order:
			if taken.has(which):
				continue
			var socket: Node3D = body.sheath_socket(which)
			if socket == null:
				continue
			taken[which] = true
			var hip: bool = which == CharacterModel.SheathSocket.HIP_MAIN or which == CharacterModel.SheathSocket.HIP_OFF
			var lift: float = 0.0
			if which == CharacterModel.SheathSocket.BACK_A:
				back_depth = _fit(weapon.model_scene, null)["thickness"]
			elif which == CharacterModel.SheathSocket.BACK_B:
				lift = back_depth
			homes[slot] = {"socket": socket, "hip": hip, "lift": lift}
			break
	return homes


## How a weapon scene lies: its bounds' longest axis is its length
## ("long", unit, pointing from the handle end - the end nearer the
## grip, the scene's origin - to the tip), its thinnest is its flat
## ("out", pointing to the fuller side: a shield's boss faces away from
## the back). "handle_end"/"tip_end" are coordinates along "long",
## "inner" the body-side face along "out". `model` may be null when the
## scene was measured before.
func _fit(scene: PackedScene, model: Node3D) -> Dictionary:
	if _bounds_cache.has(scene):
		return _bounds_cache[scene]
	var probe: Node3D = model if model else scene.instantiate()
	var box: AABB = _bounds(probe, Transform3D(), AABB(), [false])
	if probe != model:
		probe.free()
	var size: Vector3 = box.size
	var long_axis: int = size.max_axis_index()
	var thin_axis: int = size.min_axis_index()
	if long_axis == thin_axis:
		thin_axis = (long_axis + 1) % 3
	var lo: Vector3 = box.position
	var hi: Vector3 = box.end
	var long := Vector3.ZERO
	var handle_at_min: bool = absf(lo[long_axis]) <= absf(hi[long_axis])
	long[long_axis] = 1.0 if handle_at_min else -1.0
	var out := Vector3.ZERO
	var out_positive: bool = lo[thin_axis] + hi[thin_axis] >= 0.0
	out[thin_axis] = 1.0 if out_positive else -1.0
	var fit: Dictionary = {
		"long": long, "out": out, "center": box.get_center(),
		"handle_end": lo[long_axis] if handle_at_min else -hi[long_axis],
		"tip_end": hi[long_axis] if handle_at_min else -lo[long_axis],
		"inner": lo[thin_axis] if out_positive else -hi[thin_axis],
		"thickness": size[thin_axis],
	}
	_bounds_cache[scene] = fit
	return fit


## The merged bounds of every VisualInstance3D under node, in the space
## node's transforms are taken from. found[0] says whether any was.
static func _bounds(node: Node, to_root: Transform3D, box: AABB, found: Array) -> AABB:
	for child in node.get_children():
		if not child is Node3D:
			continue
		var t: Transform3D = to_root * (child as Node3D).transform
		if child is VisualInstance3D:
			var b: AABB = t * (child as VisualInstance3D).get_aabb()
			box = b if not found[0] else box.merge(b)
			found[0] = true
		box = _bounds(child, t, box, found)
	return box


func clear() -> void:
	for model in held.values() + carried.values():
		if is_instance_valid(model):
			# Off the body at once: a muzzle search this frame (Character
			# Model._held_muzzle) must not find the outgoing gun.
			if model.get_parent():
				model.get_parent().remove_child(model)
			model.queue_free()
	held.clear()
	carried.clear()


func all_alive() -> bool:
	for model in held.values() + carried.values():
		if not is_instance_valid(model):
			return false
	return true


## Hand-slot helpers come from EquipSlot, never UnitCombat: this script
## loads with unit.tscn, and naming UnitCombat here compiles it mid-load,
## before the status resources its constants preload.
static func _is_off_hand(slot: EquipSlot.Slot) -> bool:
	return EquipSlot.is_off_hand(slot)


func _gear_in(slot: EquipSlot.Slot) -> GearItem:
	var item: ItemInstance = _worn.get_item(slot)
	return item.definition as GearItem if item else null


func _weapon_in(slot: EquipSlot.Slot) -> WeaponData:
	var gear: GearItem = _gear_in(slot)
	return gear.weapon_data if gear else null
