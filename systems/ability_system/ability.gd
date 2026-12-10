class_name Ability
extends Resource
## Data for one combat ability, composed from independent pieces rather
## than one flat set of fields covering every possible ability shape —
## see AbilityTargeting and AbilityEffect for why. This resource only
## holds what's genuinely universal to every ability regardless of what
## it does: a name/icon, HOW it picks a target (targeting), WHAT happens
## when it resolves (effects, plural — an ability can combine more than
## one), turn-economy cost, and armed/cast SFX (every ability gets
## armed and used, projectile or not).
##
## Timing (waits_for_impact) and impact SFX are deliberately NOT here —
## see AbilityTiming. Only abilities with a genuinely distinct launch/
## impact shape (a projectile, a synced melee swing) assign one; most
## abilities leave Ability.timing unset entirely rather than carrying
## fields for a concept that was never relevant to them.
##
## Create instances as .tres files (editor: right-click in FileSystem >
## New Resource > Ability), assign a targeting resource and one or more
## effect resources in the Inspector.

@export var ability_name: String = "Basic Attack"
@export var icon: Texture2D
## The hue the hotbar paints the icon and its slot in (dock_slot.gd's
## Face). The icon itself is white art on black and is recoloured, so one
## set of glyphs reads as fire, holy, arcane and so on.
@export var icon_color: Color = Color(0.78, 0.74, 0.66)

## Which hotbar section this ability's own slot belongs in — NOT whether
## it can also appear in a unit's Custom hotbar section (see
## Unit.custom_slots, which references abilities regardless of
## category). Defaults to ABILITIES since most abilities are spells/
## special actions, not universal martial ones — only Basic Attack
## (Melee/Ranged), Jump, and Shove override this to COMMON.
enum Category { COMMON, ABILITIES }
@export var category: Category = Category.ABILITIES

@export var targeting: AbilityTargeting
@export var effects: Array[AbilityEffect] = []
## What the attack is made of, for combos with what's on the ground where
## it lands (SurfaceManager.touch): Fire Breath is FIRE, Frost Breath
## COLD. Kept apart from damage types for now; to be revisited with them.
@export var element: Surface.Element = Surface.Element.NONE

@export_group("Toggle")
## A toggle is switched on and off from the hotbar instead of used: it
## changes how the unit's other abilities work, or what its body can do,
## while it is on (see UnitCombat's Toggles section). No targeting or
## effects of its own, and it costs nothing to switch.
@export var is_toggle: bool = false
## Toggles sharing a group are mutually exclusive: switching one on
## switches the rest off. Empty is a group of its own.
@export var toggle_group: StringName = &""
## Set on an aim toggle: attacks go here instead of the torso.
@export var hit_location: HitLocation
## Above 0, the toggle has levels 1..max_level: clicking it while on
## steps to the next, wrapping round to 1, and switching it off keeps the
## level for next time (UnitCombat.toggle_level).
@export_range(0, 9) var max_level: int = 0
## Held on the unit for as long as the toggle is on, hidden (see
## StatusManager.add_permanent): anything a status can do, a toggle can.
@export var while_on: StatusEffect
## Switched on the moment an advantage grants it: the ability simply works,
## and the toggle is how to stop it.
@export var on_when_granted: bool = false
## A toggle CAST, unlike is_toggle above: a real cast that is on for as
## long as its caster has on_status (Fly: while flying). Using it while
## on uses toggle_off instead, with toggle_off's own costs, effects and
## animation (Fly's lands the caster). On or off is read off the status,
## never stored, so expiry or exhaustion ending the status turns it off.
@export var on_status: StatusEffect
## What using this does while it is on — embedded in the same .tres, it
## never has a hotbar slot of its own. See form_for().
@export var toggle_off: Ability

@export_group("Cost")
## Whether landing a hit requires a to-hit roll (Unit.roll_vs) before any
## effects apply, or effects just always happen. Resolved ONCE per
## use_ability() call, not per-effect — see DamageEffect's doc comment
## for why a miss needs to skip every effect together, not just damage.
@export var requires_to_hit: bool = true
## Whether this counts against the once-per-turn attack action
## (Unit.has_attacked). Every current ability does; kept as an explicit
## flag rather than assumed so a future free-action ability doesn't need
## special-casing anywhere else.
@export var uses_attack_action: bool = true
## Flat movement-budget cost, checked as a HARD PRECONDITION in
## UnitCombat.use_ability() — same "can't afford, can't attempt" pattern
## Ladder.required_move already uses (see that file), not the separate
## clamp-to-what's-affordable pattern MoveCasterEffect (Jump) uses for
## its own distance-SCALED cost. The two never overlap: this is a flat
## toll for casting the ability at all (fly.tres uses it for takeoff),
## Jump's is proportional to how far you actually jump — one clamps
## naturally to a shorter version, the other can't be "half paid."
## Defaults to 0.0, so every ability authored before this field existed
## is completely unaffected.
@export var move_cost: float = 0.0
## Flat FP cost, checked as a HARD PRECONDITION in UnitCombat.use_ability()
## — same shape as move_cost above, but NOT combat-gated: FP is a
## persistent resource that exists whether or not a fight is happening
## (unlike move_remaining, which is meaningless out of combat), so
## casting an FP-costing ability outside combat still spends it. Only
## fly.tres uses this today; every other ability defaults to 0.0 and is
## completely unaffected.
@export var fp_cost: float = 0.0

@export_group("Timing")
## Optional — see AbilityTiming's own header for the full reasoning.
## Leave unset for anything without a genuinely distinct launch/impact
## shape (buffs, passives, adjacent-target heals, ...); assign one only
## for abilities where "impact" is a real, separate moment from "use" —
## a projectile, or a melee swing synced to an animation's connect frame.
@export var timing: AbilityTiming

@export_group("Cast VFX")
## Optional per-ability composable VFX sequence — see VfxEffect. Named
## cast_vfx (not impact_vfx) because it plays starting the instant this
## ability's use is confirmed (Unit.ability_use_started), the same
## moment cast_sfx below fires — "impact" was never accurate, this is
## the whole cast-through-impact visual sequence, not just the impact
## moment specifically (a sequence can still mark its own internal
## impact beat with an ImpactSignalStep, same as always). Left unset,
## unit_vfx.gd falls back to its own generic default sequence, so you
## only need to fill this in for abilities that should look/sound
## distinct (a Fireball's [ProjectileStep, SpawnParticleStep] vs. a
## Sword Attack's plain hit).
##
## For SOUND specifically, prefer cast_sfx below / timing.impact_sfx
## over adding a PlaySoundStep here — see those fields' doc comments for
## why: this sequence's steps have their own internal lifecycle/cleanup
## logic that audio has no reason to depend on, and a purely visual
## change here has already once silently broken audio timing as a
## result. PlaySoundStep still exists and is still the right tool for a
## sound that needs precise positioning relative to a specific mid-
## sequence VFX moment with no corresponding combat signal — just not
## the default choice for the common cases anymore.
@export var cast_vfx: VfxEffect

@export_group("Armed Stance FX")
## Optional per-ability overrides for what plays the instant this
## ability becomes armed, and what plays/holds for as long as it STAYS
## armed — a composable SfxCue/VfxEffect for the one-shot enter moment
## (layering is a real, common need there), a plain AudioStream/
## PackedScene for the sustained hold (a looping asset the calling code
## just instantiates and holds, not a layered one-shot sequence —
## "layer multiple simultaneous loops" is rare enough not to warrant the
## same composition). Animation's pair is plainer still — just clip
## names, not composable resources at all — since AnimationPlayer only
## ever plays one clip at a time and already has a native "loop a clip
## indefinitely" primitive (the same one idle_animation/walk_animation
## use), so there's no equivalent need for SFX/VFX's bare-primitive
## workaround. See unit_sfx.gd/unit_vfx.gd/unit_animator.gd, which each
## own their own one of these moments. Left unset, they fall back to
## their own generic defaults. Universal to every armable ability —
## arming isn't a projectile-specific concept, unlike impact.
@export var armed_enter_sfx: SfxCue
@export var armed_hold_sfx: AudioStream
@export var armed_enter_vfx: VfxEffect
@export var armed_hold_vfx: PackedScene
## Where on the body armed_hold_vfx rides. GROUND, the default, parents it
## to the unit as it always was. Any other point (HAND for a flame held in
## the palm) carries it there every frame, following the point but not the
## bone's turn, so the scene is authored with +Y as up whatever the hand does.
@export var armed_hold_vfx_at: CharacterModel.Anchor = CharacterModel.Anchor.GROUND
## Which armed loop the body plays while this is held ready: the clips
## under "armed.enter.<this>", "armed.hold.<this>" and "armed.exit.<this>"
## in the caster's MotionSet, falling back to plain "armed.enter" and so on.
## Empty uses the plain keys. Fireball names &"charged".
@export var armed_motion: StringName = &""

@export_group("Cast SFX")
## Optional composable sound (see SfxCue) played the instant this
## ability's use is confirmed (Unit.ability_use_started) — genuinely
## universal, unlike impact_sfx (see AbilityTiming): every ability fires
## that signal, projectile or not, so even a pure self-buff can
## meaningfully want a cast sound here. Named cast_sfx rather than
## launch_sfx specifically to avoid smuggling the same projectile-only
## assumption AbilityTiming was split out to remove — this fires for
## literally every ability use.
@export var cast_sfx: SfxCue

@export_group("Cast Animation")
## The motion key the caster plays on use (ability_use_started), looked up
## in its body's MotionSet with category fallback: &"cast.charged" falls
## back to &"cast", and a body with neither plays nothing and releases at
## once. Name what the action is (&"breath", &"jump", &"cast.held"), never
## a clip; each body decides how it looks.
@export var motion: StringName = &"cast"
## Off for an ability whose effect is its own body motion (Fly's takeoff,
## Land's descent): no cast motion at all, not even the default, so the
## motion's clips play from the moment of use.
@export var plays_cast_animation: bool = true


## Whether this toggle cast (on_status) is on for unit right now.
func is_on_for(unit: Unit) -> bool:
	return on_status != null and unit.has_status(on_status)


## What using this ability does for unit right now: toggle_off while it
## is on, itself otherwise. UnitCombat.use_ability() resolves through
## this, so the player's hotbar and the AI land through the same path.
func form_for(unit: Unit) -> Ability:
	return toggle_off if toggle_off and is_on_for(unit) else self


## Whether target is a legal target for this ability from attacker's
## current position — delegates entirely to targeting, since range/LoS
## rules are its concern, not this resource's. Returns false if no
## targeting is assigned at all (a misconfigured ability, not a valid
## no-target ability — those don't exist yet, see this file's header).
func is_in_range(attacker: Unit, target) -> bool:
	if not targeting:
		return false
	return targeting.is_valid_target(attacker, target)


## Which preview overlays belong to THIS ability while it is being aimed
## (see IndicatorBase.serves(), AimingIntent.indicator_ids()) — the
## targeting shape's own ids, plus the ones that follow from what the
## ability DOES rather than what it targets.
##
## Both effect-derived cases were previously guards inside the
## indicators, keyed on the same facts from the other end:
##
## - a seeking ability replaces the straight aim line with a real
##   NavigationGrid route preview, so it takes &"seeking" INSTEAD of
##   &"line_of_sight" (line_of_sight_indicator hand-excluded these; that
##   exclusion is the erase below). Keyed on VFX composition, not on
##   targeting type, because "seeking" is a property of how a thing
##   travels — nothing stops a future one from targeting differently;
## - the flight arc belongs to a ground-point ability that actually MOVES
##   its caster (Jump), or one that flies its target (Shove), which are
##   facts about its effects list.
func indicator_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if targeting:
		ids.append_array(targeting.indicator_ids())
	if has_pathed_projectile():
		ids.erase(&"line_of_sight")
		if not ids.has(&"seeking"):
			ids.append(&"seeking")
	if (targeting is GroundPointTargeting and has_move_caster_effect()) or get_knockback_effect():
		ids.append(&"flight")
	return ids


## The PathedProjectileStep in cast_vfx.steps, if this ability has one
## — used by seeking_indicator.gd (via PlayerInteractionState) to decide
## whether to preview the real NavigationGrid route instead of
## line_of_sight_indicator.gd's straight aim line, and to read that
## step's OWN radius/avoidance_margin/height/flying/launch_height_offset
## for the preview query, so it can't disagree with what the actual cast
## will do (same WYSIWYG principle AreaIndicator uses reading
## AreaTargeting.radius directly). Derived from the actual VFX
## composition rather than a separate hand-set "is this a seeking
## ability" flag, so it can't drift out of sync with what cast_vfx
## actually plays.
func get_pathed_projectile_step() -> PathedProjectileStep:
	if not cast_vfx:
		return null
	for step in cast_vfx.steps:
		if step is PathedProjectileStep:
			return step
	return null


func has_pathed_projectile() -> bool:
	return get_pathed_projectile_step() != null


## The MoveCasterEffect in effects, if this ability has one — used by
## AbilityManager (an armed movement-budget ability like Jump shouldn't
## auto-disarm just because the attack action is spent, only once move
## budget itself runs out) and jump_indicator.gd (to preview the exact
## arc that effect will produce). Same shape as get_pathed_projectile_step
## above: derived from the actual effect composition rather than a
## separate hand-set flag, so both call sites can't independently drift
## out of sync with each other or with what the ability actually does.
func get_move_caster_effect() -> MoveCasterEffect:
	for effect in effects:
		if effect is MoveCasterEffect:
			return effect
	return null


func has_move_caster_effect() -> bool:
	return get_move_caster_effect() != null


## Is this the Hide action (a HideEffect)? Using it from Hidden doesn't
## reveal the unit (UnitCombat._finish). Read from the effects, as above.
func hides() -> bool:
	for effect in effects:
		if effect is HideEffect:
			return true
	return false


func get_knockback_effect() -> KnockbackEffect:
	for effect in effects:
		if effect is KnockbackEffect:
			return effect
	return null


## Whether unit has already spent its once-per-turn attack action on
## THIS ability's own economy. An attack after the first, while Extra
## Attack has some left (Unit.extra_attacks_left), is not spent — true only if uses_attack_action is set
## AND unit.has_attacked AND there's an actual turn for that to mean
## anything (unit.in_combat()). has_attacked is never reset
## outside a real combat's turn-advance, so without that gate
## this misreads as "permanently spent" the instant a unit ever attacks
## once. Single source of truth for this check — UnitCombat.use_ability()'s
## already_acted rejection, hotbar_slot.gd's disabled state, and
## AbilityManager's auto-disarm-on-exhaustion all call this instead of
## re-deriving it themselves; the last of those three previously did,
## without the in_combat gate — safe only by accident of its one caller's
## context, not because it actually encoded the same rule.
func attack_action_spent_by(unit: Unit) -> bool:
	if not (unit.in_combat() and uses_attack_action and unit.has_attacked):
		return false
	return not (is_attack() and unit.extra_attacks_left > 0)


## A strike with a weapon, a limb or the body (GearDamageEffect,
## StDamageEffect): what Extra Attack gives more of. Spells and other
## actions are not.
func is_attack() -> bool:
	for effect in effects:
		if effect is GearDamageEffect or effect is StDamageEffect:
			return true
	return false


## Called by UnitCombat.use_ability once a use is decided and certain to
## happen, hit or miss, before anything is shown. For an ability that
## spends something of its own on every use (ThrowAbility: the item).
func launched(_action: AbilityAction) -> void:
	pass


## Fires from a magazine with nothing left in it (WeaponData.shots).
## Checked by the same three callers as attack_action_spent_by.
func out_of_ammo(unit: Unit) -> bool:
	return unit.shots_left(self) == 0
