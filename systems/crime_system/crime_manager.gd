extends Node
## Autoload "CrimeManager". The party laying hands on what belongs to
## someone outside it (Owned) is a crime, and this is where every one is
## reported: commit(). docs/systems/crime.md.
##
## BG3's rule: a crime only counts if someone who cares saw it. Who cares
## is the owner and the owner's own people (the owner's faction). Each of
## them who is awake, not fighting, not downed, and spots the criminal by
## DetectionManager's own sight rule (cone, range, line of sight,
## darkness, and the Stealth contest for a sneaker) is a witness.
##
## The callers, one per verb:
## - taking a loose item (PickUpInteraction), a prop or a body whole
##   (the same, through Carried): THEFT, or DESECRATE for a body;
## - taking from an owned container or body's stash (watched here,
##   _on_stash_opened): THEFT, or DESECRATE for a body;
## - picking an owned lock (PickLockInteraction): LOCKPICK;
## - dragging or throwing an owned thing (PropDrag.drop,
##   ThrowAbility.launched): MOVE;
## - breaking one (Breakable.break_apart, blamed on whoever last hit or
##   set fire to it): BREAK.
##
## A seen crime is answered (react): the witness who cares most (the
## owner, if among them) confronts the criminal in data/dialogue/crime.dlg
## — give it back, talk them down (Persuasion, Intimidation), or fight.
## Talked down, the owner's people watch the party: the saved flag
## "crime_warned_<owner_id>". A second crime they see, or a failed lift
## (PickpocketInteraction.caught), while warned is a fight, no talking.
##
## Unseen, a theft in the open (an item or a prop picked up where it lay)
## is noticed: on the owner's next quiet turn (RoundClock.turn_passed)
## they find it gone and shout (Barks "thief"), then look out for the
## party for SEARCH_ROUNDS rounds. Seeing a party member while the bag
## holds something stolen from them is being caught (react). Then they
## forget. Taking from a container, or any other unseen crime, goes
## unnoticed. The search is not saved: a load forgets it.

const THEFT := &"theft"
const DESECRATE := &"desecrate"
const LOCKPICK := &"lockpick"
const MOVE := &"move"
const BREAK := &"break"

## A crime happened. crime: {kind, criminal (Unit), owner_id, what (a
## label), witnesses (Array[Unit], empty when nobody saw)}.
signal crime_committed(crime: Dictionary)

## The confrontation dialogue's opening node (data/dialogue/crime.dlg).
const CONFRONT_NODE := "crime_caught"
## Its peaceful endings: the node the conversation ended on starts so.
const LET_GO_PREFIX := "crime_let_go"
const WARNED_FLAG := "crime_warned_"
## Quiet rounds (6 s each) an owner who found their things gone keeps
## looking out for the thief, after the round they noticed.
const SEARCH_ROUNDS: int = 5
## Seconds between a searcher's looks for the party.
const SEARCH_LOOK_SECONDS: float = 0.5
## The least a witness takes to look away (crime.dlg "can_bribe"): a
## minor sum, raised to what the stolen goods are worth.
const BRIBE_FLOOR: int = 10
## An ending node id starting with this sends the criminal to the jail.
const ARREST_PREFIX := "crime_arrested"
## A summoned guard speaks once this close to the criminal...
const GUARD_TALK_REACH: float = 3.0
## ...or after this long on the way, wherever they are.
const GUARD_COME_SECONDS: float = 15.0

## The confrontation going on now: {conversation, witness, criminal,
## owner_id}, or empty.
var _confronting: Dictionary = {}

## owner_id -> {owner (Unit), what (label), noticed (bool), rounds_left}:
## owners who will notice, or are searching.
var _searching: Dictionary = {}
var _look_timer: float = 0.0
## A guard on their way to a crime: {guard, criminal, owner_id, t}, or empty.
var _summoned: Dictionary = {}

var _watched: ItemContainer
var _watched_by: Unit
var _watched_owner: Node


func _ready() -> void:
	StashManager.stash_opened.connect(_on_stash_opened)
	StashManager.stash_closed.connect(_on_stash_closed)
	Conversations.ended.connect(_on_conversation_ended)
	RoundClock.turn_passed.connect(_on_turn_passed)
	get_tree().node_added.connect(_on_node_added)


## criminal laid hands on `thing` (a prop, door, container, body, or a
## ground item): a crime of `kind` when the thing is forbidden to the
## party (Owned.forbidden) and criminal is in it. Returns the crime, or
## an empty dictionary when it was no crime.
func laid_hands(kind: StringName, criminal: Unit, thing: Node) -> Dictionary:
	if thing == null or not Owned.forbidden(thing):
		return {}
	return commit(kind, criminal, Owned.owner_of(thing), _label_of(thing))


## The crime itself: kind by criminal against owner_id's property, `what`
## naming it in the log. Finds the witnesses and says so. Empty, and
## nothing happens, when it is no crime (no owner, the owner is in the
## party, or the criminal is not).
func commit(kind: StringName, criminal: Unit, owner_id: StringName, what: String,
		from_container: bool = false) -> Dictionary:
	if not is_instance_valid(criminal) or owner_id == &"" or Owned.is_party_id(owner_id):
		return {}
	if not PartyManager.is_member(criminal):
		return {}
	var seen: Array[Unit] = witnesses_of(criminal, owner_id)
	var crime: Dictionary = {
		"kind": kind,
		"criminal": criminal,
		"owner_id": owner_id,
		"what": what,
		"witnesses": seen,
	}
	if seen.is_empty():
		SystemLog.print("Nobody saw %s %s." % [LogFormat.unit_name(criminal), _verb(kind, what)])
		if kind == THEFT and not from_container:
			_will_notice(criminal, owner_id, what)
	else:
		SystemLog.print("[b]%s sees %s %s.[/b]" % [LogFormat.unit_name(seen[0]), LogFormat.unit_name(criminal), _verb(kind, what)])
		for witness in seen:
			DetectionManager.notices(witness, criminal)
		react.call_deferred(_first_to_speak(seen, owner_id), criminal, owner_id)
	crime_committed.emit(crime)
	return crime


# --- Being caught -------------------------------------------------------

## witness caught criminal at a crime against owner_id's things: a fight
## if the owner's people already warned the party, else the
## confrontation. Deferred by commit, so whatever screen the crime came
## from (a stash, the pickpocket window) has closed first.
func react(witness: Unit, criminal: Unit, owner_id: StringName) -> void:
	if not is_instance_valid(witness) or not is_instance_valid(criminal):
		return
	if not witness.is_alive() or witness.in_combat() or criminal.in_combat():
		return
	if not _confronting.is_empty():
		return
	if not _summoned.is_empty():
		return
	if is_warned(owner_id):
		SystemLog.print("[b]%s has had enough of %s.[/b]" % [LogFormat.unit_name(witness), LogFormat.unit_name(criminal)])
		fight(witness, criminal)
		return
	if _send_guard(witness, criminal, owner_id):
		return
	confront(witness, criminal, owner_id)


# --- Guards ---------------------------------------------------------------

## BG3's guards: where a Jail keeps order for owner_id, a witness who
## isn't a guard calls one, and the nearest guard (Jail.guard_near) comes
## to the criminal and does the talking. True when one is on the way.
func _send_guard(witness: Unit, criminal: Unit, owner_id: StringName) -> bool:
	var jail: Jail = Jail.for_owner(witness, owner_id)
	if jail == null or jail.is_guard(witness):
		return false
	var guard: Unit = jail.guard_near(criminal.global_position)
	if guard == null:
		return false
	Barks.say(witness, &"guards")
	SystemLog.print("%s calls for %s." % [LogFormat.unit_name(witness), LogFormat.unit_name(guard)])
	_summoned = {"guard": guard, "criminal": criminal, "owner_id": owner_id, "t": 0.0, "repath": 0.0}
	guard.move_to(criminal.global_position)
	return true


func _guard_comes(delta: float) -> void:
	var guard: Unit = _summoned.get("guard")
	var criminal: Unit = _summoned.get("criminal")
	if not is_instance_valid(guard) or not is_instance_valid(criminal) \
			or not guard.is_alive() or not criminal.is_alive() \
			or guard.in_combat() or criminal.in_combat():
		_summoned = {}
		return
	_summoned.t += delta
	_summoned.repath -= delta
	if guard.global_position.distance_to(criminal.global_position) > GUARD_TALK_REACH \
			and _summoned.t < GUARD_COME_SECONDS:
		if _summoned.repath <= 0.0:
			_summoned.repath = 1.0
			guard.move_to(criminal.global_position)
		return
	var owner_id: StringName = _summoned.owner_id
	_summoned = {}
	guard.stop_moving()
	confront(guard, criminal, owner_id)


## The guard on the way, or null.
func summoned_guard() -> Unit:
	return _summoned.get("guard")


## Confronted where a jail keeps order, the criminal may come quietly.
func can_be_arrested() -> bool:
	var witness: Unit = _confronting.get("witness")
	return is_instance_valid(witness) and Jail.for_owner(witness, _confronting.get("owner_id", &"")) != null


## Sends criminal to owner_id's jail (Jail.imprison). False with no jail.
func arrest(criminal: Unit, owner_id: StringName) -> bool:
	var jail: Jail = Jail.for_owner(criminal, owner_id)
	if jail == null:
		return false
	jail.imprison(criminal)
	return true


## owner_id's people forget the party's crimes against them: the warning
## and any search (a served sentence, a dead owner).
func forgive(owner_id: StringName) -> void:
	_searching.erase(owner_id)
	if is_warned(owner_id):
		FlagManager.clear_flag(WARNED_FLAG + String(owner_id))


## Opens the confrontation: witness ("npc") on criminal ("player").
## False when it can't begin (another conversation, a fight).
func confront(witness: Unit, criminal: Unit, owner_id: StringName) -> bool:
	StashManager.close_stash()
	var root: DialogueNode = Conversation.index_for(Conversation.DIALOGUE_DIR).find_node(CONFRONT_NODE)
	if root == null:
		push_error("CrimeManager: no '%s' node in %s" % [CONFRONT_NODE, Conversation.DIALOGUE_DIR])
		return false
	_confronting = {"witness": witness, "criminal": criminal, "owner_id": owner_id}
	var c: Conversation = TalkInteraction.start(root, {"player": criminal, "npc": witness})
	if c == null:
		_confronting = {}
		return false
	_confronting["conversation"] = c
	return true


## The owner's people have let the party off once (saved, FlagManager).
func is_warned(owner_id: StringName) -> bool:
	return owner_id != &"" and FlagManager.has_flag(WARNED_FLAG + String(owner_id))


func warn(owner_id: StringName) -> void:
	if owner_id != &"":
		FlagManager.set_flag(WARNED_FLAG + String(owner_id))


## witness attacks criminal over it: the same escalation a conversation
## turning hostile uses (TriggerCombatEffect), witness the instigator.
func fight(witness: Unit, criminal: Unit) -> void:
	if not witness.is_hostile_to(criminal):
		witness.attacked_non_hostile_unit.emit(witness, criminal)
		FactionRelations.escalate_to_temporary_hostile(witness.faction, criminal.faction)
	CombatManager.start_combat_from_hostile_act(witness, criminal)


## The confrontation's party bag holds something stolen from its owner.
func holds_stolen() -> bool:
	return not _stolen_from(_confronting.get("owner_id", &"")).is_empty()


## Hands back everything in the party bag stolen from the confrontation's
## owner: to the owner's pockets if they are here, else the witness's.
## It is theirs again.
func give_back() -> void:
	var owner_id: StringName = _confronting.get("owner_id", &"")
	var to: Unit = Owned.unit_with_id(get_tree(), owner_id)
	if not is_instance_valid(to):
		to = _confronting.get("witness")
	if not is_instance_valid(to):
		return
	for item in _stolen_from(owner_id):
		PartyManager.inventory.remove(item)
		item.stolen_from = &""
		if item.carried:
			# A crate or body goes back on the ground by them, theirs again
			# by its own record, and so is what it still holds.
			if item.carried.contents:
				for held in item.carried.contents.items():
					if held.stolen_from != &"":
						held.owner_id = held.stolen_from
						held.stolen_from = &""
			item.carried.put_down_by(to)
		else:
			item.owner_id = owner_id
			to.pockets().put(item)
		SystemLog.print("%s hands back the %s." % [LogFormat.unit_name(_confronting.get("criminal")), item.display_name()])


## What the confrontation's witness takes to look away: BRIBE_FLOOR, or
## the worth of what the party holds stolen from the owner if more.
func bribe_price() -> int:
	var worth: int = 0
	for item in _stolen_from(_confronting.get("owner_id", &"")):
		worth += worth_of(item)
	return maxi(BRIBE_FLOOR, worth)


## Pays the bribe from the party's gold; the goods stay in the bag.
func pay_bribe() -> void:
	var price: int = bribe_price()
	if CurrencyManager.spend_gold(price):
		SystemLog.print("%s pays %s %d gold to look away." % [LogFormat.unit_name(_confronting.get("criminal")),
				LogFormat.unit_name(_confronting.get("witness")), price])


func _stolen_from(owner_id: StringName) -> Array[ItemInstance]:
	var found: Array[ItemInstance] = []
	if owner_id == &"":
		return found
	for item in PartyManager.inventory.items():
		if item is ItemInstance and item.stolen_from == owner_id:
			found.append(item)
	return found


## Who speaks for owner_id's people: the owner, if they saw.
static func _first_to_speak(seen: Array[Unit], owner_id: StringName) -> Unit:
	for unit in seen:
		if unit.persistent_id == owner_id:
			return unit
	return seen[0]


## A peaceful ending (a let_go node) warns; any other, walking off or a
## failed talk, is a fight.
func _on_conversation_ended(c: Conversation) -> void:
	if _confronting.is_empty() or _confronting.get("conversation") != c:
		return
	var was: Dictionary = _confronting
	_confronting = {}
	var witness: Unit = was.witness
	var criminal: Unit = was.criminal
	if not is_instance_valid(witness) or not is_instance_valid(criminal):
		return
	if not witness.is_inside_tree() or not criminal.is_inside_tree():
		return
	var last: String = c.current_node.id if c.current_node else ""
	if last.begins_with(LET_GO_PREFIX):
		warn(was.owner_id)
	elif last.begins_with(ARREST_PREFIX) and arrest(criminal, was.owner_id):
		pass
	elif witness.is_alive() and criminal.is_alive():
		fight(witness, criminal)


# --- Witnesses dying ------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is Unit and not node.died.is_connected(_on_unit_died):
		node.died.connect(_on_unit_died)


## Dead owners tell no tales: their search ends and the warning they gave
## the party is forgotten. Killing a witness in front of others is its
## own crime: the attack already turned their people hostile
## (attacked_non_hostile_unit).
func _on_unit_died(unit: Unit) -> void:
	var id: StringName = unit.persistent_id
	if id == &"" or PartyManager.is_member(unit):
		return
	if is_warned(id):
		SystemLog.print("With %s dead, nobody remembers the party's crimes against them." % LogFormat.unit_name(unit))
	forgive(id)


# --- Noticing later ------------------------------------------------------

## owner_id's `what` went missing in the open, unseen: the owner, if they
## are about in the thief's world, will notice on their next turn.
func _will_notice(criminal: Unit, owner_id: StringName, what: String) -> void:
	var owner: Unit = Owned.unit_with_id(get_tree(), owner_id)
	if not is_instance_valid(owner) or not owner.is_alive() or not owner.is_inside_tree():
		return
	if owner.get_world_3d() != criminal.get_world_3d():
		return
	var search: Dictionary = _searching.get(owner_id, {})
	if search.get("noticed", false):
		search["rounds_left"] = SEARCH_ROUNDS
		return
	_searching[owner_id] = {"owner": owner, "what": what, "noticed": false, "rounds_left": SEARCH_ROUNDS}


## A searcher's quiet turn: the first notices, each after counts down.
func _on_turn_passed(unit: Unit) -> void:
	for owner_id in _searching.keys():
		var search: Dictionary = _searching[owner_id]
		if search.owner != unit:
			continue
		if not search.noticed:
			if unit.is_asleep() or unit.is_downed():
				return
			search.noticed = true
			Barks.say(unit, &"thief")
			SystemLog.print("[b]%s finds the %s gone.[/b]" % [LogFormat.unit_name(unit), search.what])
			_look_for_thief(owner_id)
			return
		search.rounds_left -= 1
		if search.rounds_left <= 0:
			_searching.erase(owner_id)
			SystemLog.print("%s gives up looking for the thief." % LogFormat.unit_name(unit))
		return


func _physics_process(delta: float) -> void:
	if not _summoned.is_empty():
		_guard_comes(delta)
	if _searching.is_empty():
		return
	_look_timer -= delta
	if _look_timer > 0.0:
		return
	_look_timer = SEARCH_LOOK_SECONDS
	for owner_id in _searching.keys():
		_look_for_thief(owner_id)


## A searching owner who sees a party member while the bag holds their
## things has caught the thief. The search ends there; a gone owner's too.
func _look_for_thief(owner_id: StringName) -> void:
	var search: Dictionary = _searching.get(owner_id, {})
	var owner: Unit = search.get("owner")
	if not is_instance_valid(owner) or not owner.is_alive():
		_searching.erase(owner_id)
		return
	if not search.noticed or owner.is_asleep() or owner.is_downed() or owner.in_combat():
		return
	if _stolen_from(owner_id).is_empty():
		return
	for body in PartyManager.everyone():
		var member := body as Unit
		if member == null or not member.is_alive() or not member.is_inside_tree():
			continue
		if member.get_world_3d() != owner.get_world_3d():
			continue
		if DetectionManager.sees(owner, member):
			_searching.erase(owner_id)
			SystemLog.print("[b]%s spots %s with the %s.[/b]" % [LogFormat.unit_name(owner), LogFormat.unit_name(member), search.what])
			DetectionManager.notices(owner, member)
			react(owner, member, owner_id)
			return


## owner_id's owner is looking for a thief now (noticed, still searching).
func is_searching(owner_id: StringName) -> bool:
	return _searching.get(owner_id, {}).get("noticed", false)


## Everyone who cares about owner_id's things (the owner, and the owner's
## faction) and sees criminal now. Sleepers, the downed, anyone fighting
## and the party don't count.
func witnesses_of(criminal: Unit, owner_id: StringName) -> Array[Unit]:
	var seen: Array[Unit] = []
	var owner: Unit = Owned.unit_with_id(get_tree(), owner_id)
	for unit in UnitQuery.living_units(get_tree()):
		if unit == criminal or PartyManager.is_member(unit) or unit.is_player_controlled():
			continue
		if unit.is_downed() or unit.is_asleep() or unit.in_combat():
			continue
		if not unit.is_inside_tree() or unit.get_world_3d() != criminal.get_world_3d():
			continue
		if unit != owner and (owner == null or unit.faction != owner.faction):
			continue
		if DetectionManager.sees(unit, criminal):
			seen.append(unit)
	return seen


## item has been taken from owner_id: it is stolen, and nobody's now.
static func mark_stolen(item: ItemInstance, owner_id: StringName) -> void:
	if item == null or owner_id == &"":
		return
	item.stolen_from = owner_id
	item.owner_id = &""


## What taking `from` (or taking out of it) is called: robbing the dead
## for a body, theft for anything else. The one place that says so.
static func taking_kind(from: Node) -> StringName:
	return DESECRATE if from is Corpse else THEFT


## `thing` (a crate, a body) went into the bag whole as `item`: a crime
## when it is someone's. It and all it holds are then stolen goods, so
## they count toward the bribe and nothing more is owed for emptying it.
func took_thing(criminal: Unit, thing: Node, item: ItemInstance) -> Dictionary:
	var whose: StringName = Owned.owner_of(thing)
	var crime: Dictionary = laid_hands(taking_kind(thing), criminal, thing)
	if crime.is_empty():
		return crime
	item.stolen_from = whose
	if item.carried and item.carried.contents:
		for held in item.carried.contents.items():
			mark_stolen(held, held.owner_id if held.owner_id != &"" else whose)
	return crime


## A stolen crate or body thrown out of the bag: moving it again, a crime
## of its own against whoever it was taken from.
func threw_stolen(criminal: Unit, item: ItemInstance) -> Dictionary:
	if item == null or item.carried == null or item.stolen_from == &"":
		return {}
	return commit(MOVE, criminal, item.stolen_from, item.display_name())


## What stolen goods are worth to their owner: the shop's price for one
## (Shop.value_of_one) by the count, and for a crate or body what it holds.
static func worth_of(item: ItemInstance) -> int:
	var worth: int = Shop.value_of_one(item) * maxi(item.count, 1)
	if item.carried and item.carried.contents:
		for held in item.carried.contents.items():
			worth += worth_of(held)
	return worth


## A loose item went into the bag: a theft if it was someone's.
func took_item(criminal: Unit, item: ItemInstance, owner_id: StringName) -> Dictionary:
	if owner_id == &"" or Owned.is_party_id(owner_id):
		return {}
	mark_stolen(item, owner_id)
	return commit(THEFT, criminal, owner_id, item.display_name())


# --- Taking from an owned stash ---------------------------------------

func _on_stash_opened(stash: StashComponent, actor: Unit) -> void:
	_on_stash_closed()
	var container: ItemContainer = stash._get_inventory().get_container() if stash else null
	if container == null:
		return
	_watched = container
	_watched_by = actor
	_watched_owner = stash.get_parent()
	_watched.item_removed.connect(_on_stash_item_removed)


func _on_stash_closed() -> void:
	if _watched and _watched.item_removed.is_connected(_on_stash_item_removed):
		_watched.item_removed.disconnect(_on_stash_item_removed)
	_watched = null
	_watched_by = null
	_watched_owner = null


## Each item out of the open stash: the item's own owner, else the
## stash's.
func _on_stash_item_removed(item: ItemInstance) -> void:
	var whose: StringName = item.owner_id
	if whose == &"" and is_instance_valid(_watched_owner):
		whose = Owned.owner_of(_watched_owner)
	if whose == &"" or Owned.is_party_id(whose):
		return
	mark_stolen(item, whose)
	commit(taking_kind(_watched_owner), _watched_by, whose, item.display_name(), true)


# --- Wording ------------------------------------------------------------

static func _verb(kind: StringName, what: String) -> String:
	match kind:
		THEFT:
			return "take the %s" % what
		DESECRATE:
			return "rob %s" % what if what != "" else "rob the dead"
		LOCKPICK:
			return "pick the lock of the %s" % what
		MOVE:
			return "move the %s" % what
		BREAK:
			return "break the %s" % what
	return "meddle with the %s" % what


static func _label_of(thing: Node) -> String:
	var item: Variant = thing.get("instance")
	if item is ItemInstance:
		return (item as ItemInstance).display_name()
	var label: Variant = thing.get("display_name")
	if label is String and label != "":
		return label
	return String(thing.name).to_lower()
