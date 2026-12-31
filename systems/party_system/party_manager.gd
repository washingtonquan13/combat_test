extends Node
## Autoload singleton. Register as "PartyManager" under
## Project > Project Settings > AutoLoad.
##
## The party's own real membership — an explicit, authoritative roster,
## not a derived scene-tree query. UnitQuery.core_party_units() (the
## live "units" group filtered by is_player_controlled()/summoned_by)
## still exists and still works unchanged for every EXISTING consumer —
## this is deliberately additive, not a migration. But anything NEW that
## needs to ask "who's actually in my party" should ask THIS, not
## re-derive the same filter: a live scene query can't answer that
## question once a unit might exist without being placed in the current
## scene at all (a future character-creation flow, a debug add/remove
## menu, eventual save/load) — exactly the "stop relying on hardcoded
## party members" gap this exists to start closing.
##
## Also owns which single member, if any, is currently designated the
## player character / party leader — distinguishing "the protagonist"
## from an ordinary party member for the first time in this project.
##
## leader/members hold live Unit references, same shape as
## Unit.summoned_by/owned_demon — "who's in the party right now" is a
## question about live nodes. What fully DESCRIBES a party member as data
## is a separate, cleanly separable question, answered by PartyMemberData
## (see that file) — record_of()/adopt_record() below are the bridge
## between the two, and only a save crosses it. Travel hands the
## Character itself between bodies (WorldManager._disembody, embody()).

const UNIT_SCENE: PackedScene = preload("res://systems/unit_system/unit.tscn")

signal member_added(unit: Unit)
signal member_removed(unit: Unit)
signal leader_changed(unit: Unit)
## Nobody in the party is left standing: every member is Downed or dead.
## Checked after a member dies or goes Downed, a frame later, so a hit
## that downs one member and the AoE that drops the next both land first.
signal defeated()

## The party's shared bag. Owned here rather than by PartyOverview's
## Inventory widget, which only draws it (see Inventory.bind()), so the
## items exist, save and load whether or not any screen is up. Saved as
## its own [inventory] section, the same one the widget used to register.
## It never fills: it grows a row at a time as items reach the bottom and
## gives rows back as they empty, keeping BAG_SPARE_ROWS free below the
## lowest item and never fewer than the 13 rows the sheet shows.
const BAG_SPARE_ROWS := 3
var inventory := ItemContainer.growing(10, 13, BAG_SPARE_ROWS)

## Every group the party is currently divided into - see PartyGroup. One
## while the party is together, which is the ordinary case and the only
## one until somebody walks out of a door without the others.
var groups: Array[PartyGroup] = []

## The group the player is commanding. Everything that used to mean "the
## party" without qualification means THIS group now.
var active_group: PartyGroup = null

## Every live member across every group.
##
## Derived, not stored: the groups own their members, and a second copy
## kept in step by hand is the bug this exists to avoid. It reads exactly
## as it always did for a party that is together, which is why the eight
## or so places that consume it needed no changes at all.
##
## Because it BUILDS an array, mutating what it returns does nothing.
## Every writer goes through add_member/remove_member/clear_members,
## which target a group.
var members: Array[Unit]:
	get:
		var out: Array[Unit] = []
		for group in groups:
			for unit in group.units:
				if is_instance_valid(unit):
					out.append(unit)
		return out
var leader: Unit = null

## The party's PERSISTENT, canonical form — survives even a world that
## deliberately spawns no Units at all (see WorldManager.spawns_party()),
## like the overworld's single controllable avatar. members/leader are a
## live PROJECTION of this into real nodes for whichever world is
## currently spawning them; roster is what actually endures across a
## world swap. Same derivation as members, over the serializable form,
## built fresh on every read (PartyGroup.records). Mutating what this
## returns does nothing - load_state() and add_record() write through to
## the groups.
var roster: Array[PartyMemberData]:
	get:
		var out: Array[PartyMemberData] = []
		for group in groups:
			out.append_array(group.records)
		return out

## Set by character_creation.gd on Confirm, consumed once by whichever
## world first spawns it (today: test_arena.gd's own _build_leader();
## once WorldManager exists, its first load_world() call) — the same
## "can't build a real Unit until a world exists to place it in" bridge
## the old PendingCharacter autoload used to serve, just carrying a real
## PartyMemberData instead of a parallel set of loose ad hoc fields.
var pending_leader: PartyMemberData = null

## Members who died, captured at the moment of death and kept so they
## can be revived later. Not in any group: they aren't travelling with
## anyone.
var fallen: Array[PartyMemberData] = []


## Silently refused (with a warning) for anything that isn't a core party
## unit — mirrors the exact guard SelectionManager.select() already
## applies for "can this unit ever be treated as ours at all." Idempotent
## — adding an already-present member is a safe no-op, same convention
## SummonDemonEffect/DemonRoster already use elsewhere.
# --- Groups ----------------------------------------------------------

## The group the player is commanding, made on demand. Everything that
## predates splitting lands here, so a game that never splits has exactly
## one group and behaves as it always did.
func active() -> PartyGroup:
	if active_group == null or not groups.has(active_group):
		active_group = PartyGroup.new()
		groups.append(active_group)
	return active_group


## The group holding this unit, or null.
func group_of(unit: Unit) -> PartyGroup:
	for group in groups:
		if group.has_unit(unit):
			return group
	return null


## Every group standing in an area. More than one only on the overworld,
## where each is drawn as its own avatar - in an ordinary area everyone
## is embodied together and there is nothing left to tell them apart, so
## arriving groups merge (see merge_in_area).
func groups_in_area(area_id: StringName) -> Array[PartyGroup]:
	var found: Array[PartyGroup] = []
	for group in groups:
		# Derived, so a group whose bookkeeping drifted still answers about
		# where its people actually are.
		if group.current_area_id() == area_id:
			found.append(group)
	return found


## Splits these travellers out of whatever groups hold them into a group
## of their own. THE operation the whole model exists for: the ones left
## behind keep their group and their place, and the ones going get a
## group that can be somewhere else.
##
## Returns the group they were already in when they are all of it - a
## whole group travelling together is not a split.
func split_off(travellers: Array[Unit]) -> PartyGroup:
	var going: Array[Unit] = []
	for unit in travellers:
		if is_instance_valid(unit) and is_member(unit):
			going.append(unit)
	if going.is_empty():
		return active()

	var origin: PartyGroup = group_of(going[0])
	if origin and origin.live_units().size() == going.size():
		var whole: bool = true
		for unit in going:
			if not origin.has_unit(unit):
				whole = false
				break
		if whole:
			return origin

	var split := PartyGroup.new()
	split.embodied = true
	# The remembered value only; the split is embodied, so its real answer
	# comes from its members.
	split.abstract_area_id = origin.abstract_area_id if origin else &""
	for unit in going:
		var from_group: PartyGroup = group_of(unit)
		if from_group:
			from_group.units.erase(unit)
		split.units.append(unit)
	groups.append(split)
	prune_groups()
	return split


## Folds every group in an area into one. Called on arrival: once
## everyone is embodied in the same world there is no way to tell two
## groups apart, so keeping them separate would be bookkeeping with
## nothing behind it.
func merge_in_area(area_id: StringName) -> PartyGroup:
	var here: Array[PartyGroup] = groups_in_area(area_id)
	if here.is_empty():
		return null
	# An embodied group makes the better target: everyone ends up in the
	# form the area actually supports, rather than relying on absorb() to
	# correct the flag afterwards.
	var target: PartyGroup = here[0]
	for candidate in here:
		if candidate.embodied:
			target = candidate
			break
	for other in here:
		if other == target:
			continue
		target.absorb(other)
	if active_group in here:
		active_group = target
	prune_groups()
	return target


## Drops groups nobody is in any more. A group is a set of people, so an
## empty one is not a place - it is nothing.
func prune_groups() -> void:
	for group in groups.duplicate():
		if group.is_empty() and group != active_group:
			groups.erase(group)
	if active_group and active_group.is_empty() and groups.size() > 1:
		groups.erase(active_group)
		active_group = groups[0]


## Everyone in the party, in whichever form each is currently in: live
## Units for an embodied group, Characters (no body) for an abstract one.
##
## Untyped on purpose — it is deliberately a mix, and which of the two
## a group contributes is a property of where that group is standing,
## not of the member. Anything that has to show or count THE WHOLE
## PARTY wants this rather than members or roster, both of which see
## only half of a split one.
func everyone() -> Array:
	var out: Array = []
	for group in groups:
		for unit in group.live_units():
			out.append(unit)
		for c in group.characters:
			if is_instance_valid(c):
				out.append(c)
	return out


# --- Membership ------------------------------------------------------

func add_member(unit: Unit, into: PartyGroup = null) -> void:
	if not unit.is_player_controlled() or unit.summoned_by != null:
		push_warning("PartyManager.add_member refused: %s isn't a core party member." % unit.name)
		return
	if unit in members:
		return
	var group: PartyGroup = group_of(unit)
	if group == null:
		group = into if into else active()
		group.units.append(unit)
	group.embodied = true
	unit.died.connect(_on_member_died)
	unit.downed_changed.connect(_on_member_downed_changed)
	member_added.emit(unit)


## Removes the roster ENTRY only — does not touch the live Unit node or
## the scene tree at all. Deliberately separate concerns: whether a
## dismissed/removed party member's node should be freed, hidden, or
## left standing in the world is a decision for whatever future feature
## actually calls this (the debug add/remove menu, e.g.), not something
## this file should assume. Clears leader too if the removed unit WAS
## the leader — you can't lead a party you're not in.
func remove_member(unit: Unit) -> void:
	if unit not in members:
		return
	var group: PartyGroup = group_of(unit)
	if group:
		group.units.erase(unit)
	if unit.died.is_connected(_on_member_died):
		unit.died.disconnect(_on_member_died)
	if unit.downed_changed.is_connected(_on_member_downed_changed):
		unit.downed_changed.disconnect(_on_member_downed_changed)
	if leader == unit:
		leader = null
		leader_changed.emit(null)
	member_removed.emit(unit)


func _on_member_died(unit: Unit) -> void:
	fallen.append(record_of(unit.character))
	remove_member(unit)
	_check_defeat.call_deferred()


func _on_member_downed_changed(unit: Unit) -> void:
	if unit.is_downed():
		_check_defeat.call_deferred()


## Whether nobody in the party is standing. A group off in another area
## (not embodied) is out of harm's way, so it still counts as standing.
## The party's summoned demons do not: losing is about the party itself.
func is_defeated() -> bool:
	for group in groups:
		if not group.embodied:
			if not group.characters.is_empty():
				return false
			continue
		for unit in group.units:
			if is_instance_valid(unit) and unit.is_alive() and not unit.is_downed():
				return false
	return true


func _check_defeat() -> void:
	if is_defeated():
		defeated.emit()


func is_member(unit: Unit) -> bool:
	return unit in members


# --- Chain (follow the leader) ---------------------------------------
#
# BG3-style chaining: out of combat, moving some of the party drags the
# rest of it along behind whoever was moved. FormationPlanner asks
# chain_followers() which members should come and gives each a ring slot
# around the destination; this file owns who is chained and stops the
# walkers if a fight breaks out on the way.

## How far from the moved unit a member can be and still be pulled along.
## Same-world is the hard rule (see chain_followers); this keeps a member
## parked across a big map from setting off on a long walk because
## somebody else took three steps.
const CHAIN_MAX_DISTANCE: float = 40.0

## Members deliberately left behind, by persistent_id so the choice
## survives the unit being relocated or respawned in another world.
## Chained is the default, so only the exceptions are stored. Not saved:
## a reload brings everyone back on the chain.
var _unchained: Dictionary = {}

## Units currently walking because the chain moved them, so a fight
## starting can stop them rather than let them stroll into it.
var _chain_walkers: Array[Unit] = []


## Leave a member behind (false) or put it back on the chain (true).
func set_chained(unit: Unit, chained: bool) -> void:
	if unit == null:
		return
	if unit.persistent_id == &"":
		unit.persistent_id = Unit.generate_persistent_id()
	if chained:
		_unchained.erase(unit.persistent_id)
	else:
		_unchained[unit.persistent_id] = true


func is_chained(unit: Unit) -> bool:
	if unit == null:
		return false
	return unit.persistent_id == &"" or not _unchained.has(unit.persistent_id)


## The party members who should follow `mover` when the player moves
## `moved` (which includes mover), in roster order so their ring slots
## are deterministic.
##
## Empty when mover is not a party member or is in combat: chaining is a
## free-roam comfort, and a combat move is one unit on its own turn.
## Followers must be in the same world (World3D) as mover and within
## CHAIN_MAX_DISTANCE, out of combat, alive and standing, chained, and
## free to take an order — can_be_commanded(), which lets a member that
## is still WALKING (very likely from the previous chain move) be
## re-targeted, but not one mid-ability.
func chain_followers(mover: Unit, moved: Array[Unit]) -> Array[Unit]:
	var out: Array[Unit] = []
	if not is_instance_valid(mover) or not mover.is_inside_tree():
		return out
	if not is_member(mover) or mover.in_combat():
		return out
	var world: World3D = mover.get_world_3d()
	var group: PartyGroup = group_of(mover)
	for unit in members:
		if unit in moved:
			continue
		# Only mover's own group: a split-off group is somewhere else by
		# definition, even if it happens to share a world.
		if group and not group.has_unit(unit):
			continue
		if not unit.is_inside_tree() or unit.get_world_3d() != world:
			continue
		if not unit.is_alive() or unit.is_downed() or unit.in_combat():
			continue
		if not is_chained(unit) or not unit.can_be_commanded():
			continue
		if unit.distance_to(mover) > CHAIN_MAX_DISTANCE:
			continue
		out.append(unit)
	return out


## Called by FormationPlanner after it has ordered the chain's walkers.
func note_chain_walkers(walkers: Array[Unit]) -> void:
	_chain_walkers = _chain_walkers.filter(func(u): return is_instance_valid(u))
	for unit in walkers:
		if not _chain_walkers.has(unit):
			_chain_walkers.append(unit)


## A fight starting near the chain stops the walkers who were only coming
## along. Anyone the fight pulled in is the encounter's now and is left
## alone; anyone it did not is halted where they stand instead of walking
## on to a destination that is now a battlefield. Only walkers in a world
## where a player unit just entered combat are stopped, so a fight
## elsewhere does not freeze a chain walking here.
func _on_party_entered_combat(unit: Unit) -> void:
	if not is_instance_valid(unit) or not unit.is_player_controlled() or not unit.is_inside_tree():
		return
	var world: World3D = unit.get_world_3d()
	var still: Array[Unit] = []
	for walker in _chain_walkers:
		if not is_instance_valid(walker):
			continue
		if walker.is_inside_tree() and walker.get_world_3d() == world:
			if not walker.in_combat() and walker.is_moving():
				# Announced: a silent stop leaves the walk animation running.
				walker.stop_moving()
			continue
		still.append(walker)
	_chain_walkers = still


func _on_combat_started_for_chain(turn_order: Array[Unit]) -> void:
	for unit in turn_order:
		if is_instance_valid(unit) and unit.is_player_controlled():
			_on_party_entered_combat(unit)
			return


## Must already be a member — leader is a role WITHIN the roster, not an
## independent designation with its own separate validity check.
func set_leader(unit: Unit) -> void:
	if not is_member(unit):
		push_warning("PartyManager.set_leader refused: %s isn't a party member." % unit.name)
		return
	if leader == unit:
		return
	leader = unit
	leader_changed.emit(unit)


func is_leader(unit: Unit) -> bool:
	return unit != null and unit == leader


## The leader's alignment regardless of which world is currently loaded —
## the live leader Unit if one is spawned (an ordinary area), otherwise
## the roster's own is_leader record (the overworld, which spawns no
## Units at all — see spawns_party()). Falls through to 0 (dead centre)
## only when there's genuinely no leader anywhere yet (before chargen).
## Read every frame by OverworldAvatar's alignment-driven spin, which is
## exactly the "need this outside a level" case members/leader alone
## can't answer.
func leader_alignment() -> int:
	if leader:
		return leader.alignment
	var c: Character = _abstract_leader()
	return c.alignment if c else 0


## The leader's Light/Dark tendency, read the same two ways as
## leader_alignment(); 0 before there is any leader.
func leader_tendency() -> int:
	if leader:
		return leader.tendency
	var c: Character = _abstract_leader()
	return c.tendency if c else 0


## Writes alignment to WHICHEVER of the live leader Unit / bodiless leader
## Character currently exists — one object either way, so the value
## travels with it. Not gated on
## OS.is_debug_build() here — that belongs to the caller (the debug
## panel); this is just a plain setter mirroring leader_alignment()'s own
## dual read path.
func set_leader_alignment(value: int) -> void:
	if leader:
		leader.alignment = value
	var c: Character = _abstract_leader()
	if c:
		c.alignment = value


## The leader while nobody has a body: the Character whose last body led.
func _abstract_leader() -> Character:
	for group in groups:
		for c in group.characters:
			if is_instance_valid(c) and c.body_state.get("is_leader", false):
				return c
	return null


## --- Bodies and records ---
## A member is one Character for the whole game. In an area it is a Unit's
## child; on the overworld it waits under the holder node below, held by
## its group (WorldManager._disembody hands it over, embody() gives it a
## new body). Records are made from it on demand and only for saving.

## Where Characters with no body live, so they stay in the tree's care
## (and are freed) without being in any world. Never in the "units" group.
var _holder: Node = null


func _character_holder() -> Node:
	if not is_instance_valid(_holder):
		_holder = Node.new()
		_holder.name = "Characters"
		add_child(_holder)
	return _holder


## Gives every live member an id, which is what SaveManager's transform
## table is keyed by. An area's authored bootstrap party arrives without
## one; from here the record carries it.
func assign_ids() -> void:
	for unit in members:
		if unit.persistent_id == &"":
			unit.persistent_id = Unit.generate_persistent_id()


## A fresh snapshot of one member. The rules side is the Character's own
## (Character.to_record); the body's fields come from the body if it has
## one, else from what its last body left in body_state. The id travels
## with the record, so a respawned member is still the same person to
## anything that wrote their name down.
func record_of(c: Character) -> PartyMemberData:
	var data: PartyMemberData = c.to_record()
	var unit: Unit = c.body
	if unit:
		if unit.persistent_id == &"":
			unit.persistent_id = Unit.generate_persistent_id()
		data.id = unit.persistent_id
		data.move_speed = unit.move_speed
		data.is_leader = is_leader(unit)
		data.selected_color = unit.selected_color
		data.hover_color = unit.hover_color
	else:
		var state: Dictionary = c.body_state
		data.id = state.get("id", &"")
		data.move_speed = state.get("move_speed", data.move_speed)
		data.is_leader = state.get("is_leader", false)
		data.selected_color = state.get("selected_color", data.selected_color)
		data.hover_color = state.get("hover_color", data.hover_color)
	return data


## Kept for callers that still say capture: record_of a unit's Character.
func _capture_one(unit: Unit) -> PartyMemberData:
	return record_of(unit.character)


## A bodiless Character made from a record, under the holder. The record's
## body fields go into body_state for the body it will get.
func adopt_record(record: PartyMemberData) -> Character:
	var c := Character.new()
	_character_holder().add_child(c)
	c.from_record(record)
	c.body_state = {
		"id": record.id,
		"move_speed": record.move_speed,
		"selected_color": record.selected_color,
		"hover_color": record.hover_color,
		"is_leader": record.is_leader,
	}
	return c


## Parks a Character with no body under the holder.
func hold(c: Character) -> void:
	if c.get_parent():
		c.get_parent().remove_child(c)
	_character_holder().add_child(c)


## Frees every bodiless Character: what load_state replaces.
func _free_held() -> void:
	for group in groups:
		group.characters.clear()
	if is_instance_valid(_holder):
		for child in _holder.get_children():
			_holder.remove_child(child)
			child.free()


## Disconnects every current member's died signal and lets go of the live
## Units — called while they are still valid enough to safely disconnect
## from (right before whoever owns their world frees it). Each Unit keeps
## its own Character and goes with its world; no copy is left behind, so a
## member is never both a body and a bodiless Character. (Travel hands the
## real Character over instead: WorldManager._disembody.) Deliberately
## does not emit member_removed/leader_changed: nothing needs to react to
## an incremental teardown here, since every listener is about to see a
## whole new world via WorldManager's own world_loaded signal instead.
func clear_members() -> void:
	for unit in members:
		if is_instance_valid(unit) and unit.died.is_connected(_on_member_died):
			unit.died.disconnect(_on_member_died)
		if is_instance_valid(unit) and unit.downed_changed.is_connected(_on_member_downed_changed):
			unit.downed_changed.disconnect(_on_member_downed_changed)
	for group in groups:
		group.units.clear()
		group.embodied = false
	leader = null


## Registered from HERE rather than named by SaveManager: adding a system
## that persists should never be an edit to the save system again, and a
## hand-maintained list somewhere else is a second place to remember
## something.
##
## DEFERRED because this autoload is created BEFORE SaveManager (see
## project.godot's [autoload] order) — the `SaveManager` identifier cannot
## be resolved yet while this _ready() runs. A deferred call lands once
## every autoload is up, which is still long before anything can ask for a
## save.
func _ready() -> void:
	_register_persistence.call_deferred()
	# CombatManager sits earlier in [autoload], so it is resolvable here.
	CombatManager.combat_started.connect(_on_combat_started_for_chain)
	CombatManager.unit_joined_combat.connect(_on_party_entered_combat)


## Torn down explicitly: both autoloads outlive most things but not each
## other at quit, and a connection left on CombatManager would call into
## a freed PartyManager.
func _exit_tree() -> void:
	if CombatManager.combat_started.is_connected(_on_combat_started_for_chain):
		CombatManager.combat_started.disconnect(_on_combat_started_for_chain)
	if CombatManager.unit_joined_combat.is_connected(_on_party_entered_combat):
		CombatManager.unit_joined_combat.disconnect(_on_party_entered_combat)


## No `after`: load_state() below rebuilds groups and records straight out
## of the save's own dictionary, resolving names through
## SpawnableUnitDatabase/AbilityDatabase/SkillDatabase/ItemDatabase —
## resource databases, not saved systems. Nothing FlagManager,
## DemonRoster or CurrencyManager restore is read
## from here.
func _register_persistence() -> void:
	SaveManager.register(&"party", self)
	SaveManager.register(&"inventory", inventory)


## --- Save/load ---
## See SaveManager, the sole caller of both. group.records is built fresh
## from every member on each read, so a save mid-area writes this
## session's HP and equipment, not the last transition's.
## GROUPS, not one flat list. A flat list cannot say where anybody is,
## so saving a split party and loading it reunited everyone in one
## place — nobody lost, but where they were standing gone.
##
## "members" is still written alongside, as the union, so a save from
## this build stays readable by anything that only knows the old shape
## (the save LISTING reads meta only, but the symmetry is cheap).
func save_state() -> Dictionary:
	var group_entries: Array = []
	var flat: Array[Dictionary] = []
	for group in groups:
		var records: Array = []
		for record in group.records:
			var written: Dictionary = _save_one(record)
			records.append(written)
			flat.append(written)
		group_entries.append({
			# Where they ARE, derived — a save should record reality, not the
			# last thing anybody wrote down. The on-disk key keeps its old
			# name so saves written before this still load.
			"area_id": String(group.current_area_id()),
			"embodied": group.embodied,
			"overworld_position": group.overworld_position,
			"overworld_map": _overworld_map(),
			"members": records,
		})

	return {
		"groups": group_entries,
		"active": maxi(0, groups.find(active_group)),
		"members": flat,
		"fallen": fallen.map(_save_one),
	}


## The map the overworld is now, which overworld_position is a place on.
func _overworld_map() -> String:
	var area: AreaDefinition = AreaDatabase.find(&"overworld")
	return area.scene_path if area else ""


func _save_one(record: PartyMemberData) -> Dictionary:
	# "" for a null entry, not skipped — custom_slots in particular is a
	# fixed-size array of hotbar slots (see Unit.custom_slots's own
	# default: 6 nulls, meaning 6 empty slots), so which INDEX is empty
	# is real information; dropping null entries would shift every
	# later filled slot down on load. Same treatment for abilities for
	# consistency, even though nothing authors a null there today.
	var abilities: Array[String] = []
	for ability in record.abilities:
		abilities.append(ability.ability_name if ability else "")
	var custom_slots: Array[String] = []
	for ability in record.custom_slots:
		custom_slots.append(ability.ability_name if ability else "")
	# By ItemDefinition.id, like the bag itself (ItemContainer.save_state).
	var pinned_items: Array[String] = []
	for item in record.pinned_items:
		if item and item.id != &"":
			pinned_items.append(String(item.id))

	var skills: Array[Dictionary] = []
	for skill_record in record.skills:
		skills.append({
			"skill_name": skill_record.skill.skill_name,
			"levels_purchased": skill_record.levels_purchased,
		})

	# Slot keys stay as their raw EquipSlot.Slot int — ConfigFile's Variant
	# round-trip preserves a Dictionary[int, String] exactly, so there's
	# no need to stringify the key the way JSON would have forced.
	var equipment: Dictionary = {}
	for slot in record.equipment:
		var item: ItemInstance = record.equipment[slot]
		equipment[slot] = item.to_dict()

	return {
		"definition_id": record.definition.id if record.definition else "",
		"is_leader": record.is_leader,
		# WITHOUT this the id does not survive the file, every record loads
		# nameless, and anything that wrote a unit down — a turn order, a
		# saved position, which group somebody is in — finds nobody.
		"id": String(record.id),
		"display_name": record.display_name,
		# The one unavoidable path-not-id exception — Texture2D has no id
		# field and no database (see SaveManager's own header on this).
		"portrait_path": record.portrait_texture.resource_path if record.portrait_texture else "",
		# A picture taken in character creation is no file.
		"portrait_picture": record.portrait_texture.get_meta(PartyMemberData.PICTURE, PackedByteArray()) \
				if record.portrait_texture else PackedByteArray(),
		# By path as well: a preset is a file of its own (data/characters/).
		"look_path": record.look.resource_path if record.look else "",
		"facial_hair_path": record.facial_hair.resource_path if record.facial_hair else "",
		"hair_path": record.hair.resource_path if record.hair else "",
		"skin_tone": record.skin_tone.to_html(false),
		"colours": LookColours.to_save(record.colours),
		"faction": record.faction,
		"selected_color": record.selected_color,
		"hover_color": record.hover_color,
		"stats": record.stats,
		"advantages": record.advantages,
		"move_speed": record.move_speed,
		"alignment": record.alignment,
		"tendency": record.tendency,
		"abilities": abilities,
		"custom_slots": custom_slots,
		"pinned_items": pinned_items,
		"active_weapon_set": record.active_weapon_set,
		"skills": skills,
		"equipment": equipment,
	}


## Rebuilds roster from a save file — does NOT touch members/leader
## (still cleared from whatever WorldManager.unload() already did; see
## SaveManager's own load order). spawn_party() reads roster once the
## destination area actually exists, same as an ordinary world
## transition.
func load_state(state: Dictionary) -> void:
	_free_held()
	groups.clear()
	active_group = null
	fallen.clear()
	for entry in state.get("fallen", []):
		fallen.append(_load_one(entry))

	var entries: Array = state.get("groups", [])
	if entries.is_empty():
		# A save written before groups existed: one flat member list, no
		# group data. Loading it as a single group IS the migration, and it
		# is also exactly what an unsplit party looks like, so there is one
		# path rather than two.
		var restored := PartyGroup.new()
		restored.abstract_area_id = StringName(state.get("area_id", ""))
		for entry in state.get("members", []):
			restored.add_record(_load_one(entry))
		groups.append(restored)
		active_group = restored
		return

	for entry in entries:
		var group := PartyGroup.new()
		group.abstract_area_id = StringName(entry.get("area_id", ""))
		# Always false on load: records are the truth until somebody spawns
		# them, and a group claiming to be embodied with no Units would be
		# rebuilt from a snapshot it thinks it does not need.
		group.embodied = false
		# A place on another map means nothing on this one: they walk in at
		# its start instead (Overworld._make_avatar).
		if entry.get("overworld_map", "") == _overworld_map():
			group.overworld_position = entry.get("overworld_position", Vector3.ZERO)
		for member in entry.get("members", []):
			group.add_record(_load_one(member))
		groups.append(group)

	if groups.is_empty():
		groups.append(PartyGroup.new())
	var index: int = clampi(int(state.get("active", 0)), 0, groups.size() - 1)
	active_group = groups[index]


func _load_one(entry: Dictionary) -> PartyMemberData:
	var record := PartyMemberData.new()

	var definition_id: String = entry.get("definition_id", "")
	if definition_id != "":
		record.definition = SpawnableUnitDatabase.find(definition_id)

	record.is_leader = entry.get("is_leader", false)
	record.id = StringName(entry.get("id", ""))
	record.display_name = entry.get("display_name", "")

	var portrait_path: String = entry.get("portrait_path", "")
	if portrait_path != "":
		record.portrait_texture = load(portrait_path) as Texture2D
	else:
		record.portrait_texture = PartyMemberData.picture_from(entry.get("portrait_picture", PackedByteArray()))
	var look_path: String = entry.get("look_path", "")
	if look_path != "" and ResourceLoader.exists(look_path):
		record.look = load(look_path) as CharacterPreset
	var beard_path: String = entry.get("facial_hair_path", "")
	if beard_path != "" and ResourceLoader.exists(beard_path):
		record.facial_hair = load(beard_path) as BeardStyle
	var hair_path: String = entry.get("hair_path", "")
	if hair_path != "" and ResourceLoader.exists(hair_path):
		record.hair = load(hair_path) as HairStyle
	record.skin_tone = Color.html(entry.get("skin_tone", "ffffff"))
	record.colours = LookColours.from_save(entry.get("colours", {}))

	record.faction = entry.get("faction", &"player")
	record.selected_color = entry.get("selected_color", record.selected_color)
	record.hover_color = entry.get("hover_color", record.hover_color)
	record.stats = entry.get("stats", {})
	record.advantages = entry.get("advantages", {})
	record.move_speed = entry.get("move_speed", record.move_speed)
	record.alignment = entry.get("alignment", record.alignment)
	record.tendency = entry.get("tendency", record.tendency)

	# "" means the slot was empty at save time (see _save_one's own note
	# on custom_slots being fixed-size and index-meaningful) — append
	# null to preserve that position, not skip it. Only a NON-empty name
	# that fails to resolve is a real data problem worth a warning.
	for ability_name in entry.get("abilities", []):
		if ability_name == "":
			record.abilities.append(null)
			continue
		var ability: Ability = AbilityDatabase.find(ability_name)
		if ability:
			record.abilities.append(ability)
		else:
			push_warning("PartyManager.load_state: unknown ability '%s'" % ability_name)
			record.abilities.append(null)
	for ability_name in entry.get("custom_slots", []):
		if ability_name == "":
			record.custom_slots.append(null)
			continue
		var ability: Ability = AbilityDatabase.find(ability_name)
		if ability:
			record.custom_slots.append(ability)
		else:
			push_warning("PartyManager.load_state: unknown ability '%s'" % ability_name)
			record.custom_slots.append(null)
	# Absent from a save written before hotbar pins: none.
	for item_id in entry.get("pinned_items", []):
		var item: ItemDefinition = ItemDatabase.find(StringName(item_id))
		if item:
			record.pinned_items.append(item)
		else:
			push_warning("PartyManager.load_state: unknown pinned item '%s'" % item_id)

	# Absent from a save written before weapon sets: set I, the default.
	record.active_weapon_set = clampi(int(entry.get("active_weapon_set", 0)), 0, EquipSlot.WEAPON_SETS.size() - 1)

	for skill_entry in entry.get("skills", []):
		var skill: Skill = SkillDatabase.find(skill_entry.get("skill_name", ""))
		if not skill:
			continue
		var skill_record := PartySkillRecord.new()
		skill_record.skill = skill
		skill_record.levels_purchased = skill_entry.get("levels_purchased", 1)
		record.skills.append(skill_record)

	for slot in entry.get("equipment", {}):
		# A bare id is a save from before per-copy item state.
		var item: ItemInstance = ItemInstance.from_dict(entry["equipment"][slot])
		if item and item.gear_data:
			record.equipment[slot] = item

	return record


## Instantiates one party member from a snapshot and places it in world —
## definition.unit_scene if the record carries a species (a recruited
## demon or authored companion), plain unit.tscn otherwise (a character-
## creation leader has no species template at all). Assigning definition
## first, when present, fires Unit's own cascading setter before every
## recorded field is written on top of it — the same cascade-then-
## override order Unit.definition's own setter documents, so anything
## individually progressed (HP after damage, a trained skill)
## always wins over the species baseline it started from.
func spawn_member(record: PartyMemberData, world: Node, spawn_point: Node3D) -> Unit:
	# The definition cascade first, then the record on top of it, so an
	# explicitly recorded stat still wins over the species default — the
	# same order this has always used (Character.from_record).
	return spawn_body(adopt_record(record), world, spawn_point)


## A new body for a Character that has none, in `world` at spawn_point.
## definition.unit_scene if it has a species (a recruited demon or
## authored companion), plain unit.tscn otherwise (a character-creation
## leader has no species template at all).
##
## The Character goes in BEFORE add_child. Unit._enter_tree is what adopts
## the model a definition names, so a definition arriving afterwards hands
## over a model nothing will ever read — and every party member restored
## from a roster once came back with no mesh at all. Invisible, through
## world travel, every save load, and every reload of the same area, and
## nothing reported it: a bodiless unit walks and fights normally.
func spawn_body(c: Character, world: Node, spawn_point: Node3D) -> Unit:
	var scene: PackedScene = UNIT_SCENE
	if c.definition and c.definition.unit_scene:
		scene = c.definition.unit_scene
	var unit: Unit = scene.instantiate()
	unit.adopt_character(c)
	world.add_child(unit)
	unit.global_transform = spawn_point.global_transform
	return unit


## Makes every member of this group exist as a Unit in `world`.
##
## The distinction that used to drive this — relocate an EMBODIED group,
## spawn an ABSTRACT one — assumed a group is wholly one or the other.
## It is not: absorb() merges an abstract group into an embodied one
## (that is what happens when a group walks into an area where another
## is standing), and the result has live units for some members and only
## records for the rest. Taking the relocate branch then carried the
## units and silently dropped everyone else — no Unit, so no portrait,
## nothing selectable, and nothing to find them by.
##
## No correlation needed: a member is either a live unit or a bodiless
## Character, never both, so the Characters are exactly who is missing.
##
## `staying` are members already standing in this world (the group the
## travellers were absorbed into): they keep their places.
func embody(group: PartyGroup, world: Node, spawn_point: Node3D, staying: Array[Unit] = []) -> void:
	if group == null or not is_instance_valid(world):
		return

	group.embodied = true
	_give_bodies(group, world, spawn_point, false)

	# Every arrival together, so the landing ring is built around the
	# whole arriving party rather than around whichever half happened to
	# already exist.
	if spawn_point:
		var arriving: Array[Unit] = group.live_units().filter(
			func(u: Unit) -> bool: return not staying.has(u))
		relocate(arriving, world, spawn_point)


## Kept as the whole-party form for any caller that means "the party"
## without qualification. Everything that travels goes through the
## group form below, because who is arriving is the question groups
## exist to answer.
func spawn_party(world: Node, spawn_point: Node3D) -> void:
	spawn_group(active(), world, spawn_point)


## Gives this group's bodiless members live Units in `world`, laid out
## on the landing ring. The group becomes embodied.
func spawn_group(group: PartyGroup, world: Node, spawn_point: Node3D) -> void:
	group.embodied = true
	_give_bodies(group, world, spawn_point, true)


## One body per bodiless Character in the group, each the same Character
## it travelled as. `place` lays them on the landing ring (spawn_group);
## otherwise they land on the point and embody's relocate spreads them.
func _give_bodies(group: PartyGroup, world: Node, spawn_point: Node3D, place: bool) -> void:
	var waiting: Array[Character] = []
	for c in group.characters:
		if is_instance_valid(c):
			waiting.append(c)
	group.characters.clear()
	var followers: Array[Character] = waiting.filter(
		func(c: Character) -> bool: return not c.body_state.get("is_leader", false))
	for c in waiting:
		var leads: bool = c.body_state.get("is_leader", false)
		var unit: Unit = spawn_body(c, world, spawn_point)
		if place:
			place_at_landing(unit, spawn_point, -1 if leads else followers.find(c), followers.size())
		if not group.units.has(unit):
			group.units.append(unit)
		add_member(unit, group)
		if leads:
			set_leader(unit)


## Puts a unit down at the party's landing point. follower_index of -1
## means the leader, who lands exactly on the marker — it is the one
## position every door and spawn point was actually authored at. Everyone
## else takes a ring slot around it, snapped to a valid cell so raw trig
## can't drop them inside a wall or off a ledge.
##
## Shared by spawn_party (building units from roster) and relocate (moving
## units that already exist between worlds), so the two agree on where a
## party lands rather than each doing its own arithmetic.
func place_at_landing(unit: Unit, spawn_point: Node3D, follower_index: int, follower_count: int) -> void:
	unit.global_transform = spawn_point.global_transform

	# The leader wants the marker itself — it is the one position every
	# door and spawn point was actually authored at — and followers want a
	# ring slot around it.
	var target: Vector3 = spawn_point.global_position
	if follower_index >= 0 and follower_count > 0:
		target += FormationPlanner.ring_offset(
			follower_index, follower_count, unit.formation_spread_radius)

	# Occupancy is checked live on every query, so each placement in this
	# loop sees the ones before it, and whoever arrived last (worlds
	# outlive the player) still standing on the marker. The query excludes
	# the unit itself and resolves the DESTINATION's grid through it.
	var clearance: float = unit.radius + unit.avoidance_margin
	# The LEADER goes through this too, which it did not before. Landing it
	# on the marker unconditionally was fine while a world was rebuilt on
	# every visit — nobody could already be there. Now the marker is a spot
	# in a world that kept running, and two people on one spot do not stay
	# on one spot: they shove each other apart every physics frame, upward,
	# for as long as they overlap. A snap that finds the marker free
	# returns the marker, so the authored position is still honoured
	# whenever honouring it is possible.
	var resolved: Dictionary = NavigationGrid.nearest_valid_point(
		get_tree(), target, clearance, false, unit)
	if resolved.found:
		unit.global_position = resolved.point
		return

	# The unsnapped ring slot, NOT the marker.
	#
	# Leaving a follower where it started means leaving it exactly on the
	# marker — on top of the leader, and on top of every other follower
	# whose snap also failed. Stacked CharacterBody3Ds resolve the overlap
	# by shoving each other apart every physics frame, and with gravity
	# pinning them together the resolution goes UP: the stack climbs, a
	# few units per second, for as long as it exists. That is how a party
	# member ends up thousands of units above a floor it never walked off
	# — and why it looked like a placement bug when it is really a
	# placement that never happened.
	#
	# An unsnapped slot may be somewhere imperfect. Everyone occupying one
	# point is not imperfect, it is broken.
	unit.global_position = target


## Moves party members that are ALREADY EMBODIED from whatever world they
## are in into `world`, landing them like a fresh spawn.
##
## This is what travel does now, instead of capture-into-roster and
## rebuild-from-roster on the other side. That round trip was lossy by
## construction — _capture_one copies a fixed list of fields, so anything
## added to Unit and not to that list silently vanished on every area
## transition — and it could only ever move the party as a whole, since
## roster has no notion of who is going. Reparenting carries the real
## thing: buffs, in-flight state, equipment, everything.
##
## Rungs 2 and 3a are what make this work rather than merely compile:
## every query, AI check, detection sweep and navigation query derives its
## world from the unit's own get_world_3d(), so a unit that changes parent
## is simply, immediately, in the other world.
func relocate(units: Array[Unit], world: Node, spawn_point: Node3D) -> void:
	var movers: Array[Unit] = []
	for unit in units:
		if is_instance_valid(unit) and unit.is_inside_tree():
			movers.append(unit)
	if movers.is_empty() or not is_instance_valid(world) or spawn_point == null:
		return

	# Leader first, so the ring is built around whoever holds the marker.
	movers.sort_custom(func(a: Unit, b: Unit) -> bool:
		return is_leader(a) and not is_leader(b))

	var has_leader: bool = is_leader(movers[0])
	var follower_count: int = movers.size() - (1 if has_leader else 0)
	var follower_index: int = 0

	for unit in movers:
		# A half-finished walk carries a destination in the OLD world's
		# coordinates and a path through its navigation grid. Neither
		# means anything here.
		unit.force_stop_movement()
		# Out of any pit too: that is a place in the old world.
		Space.enter(unit, Space.WORLD)
		unit.reparent(world, false)

		if is_leader(unit):
			place_at_landing(unit, spawn_point, -1, follower_count)
		else:
			place_at_landing(unit, spawn_point, follower_index, follower_count)
			follower_index += 1
