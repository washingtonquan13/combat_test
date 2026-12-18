class_name Surface
extends Resource
## Data for one area TYPE (Fire, Grease, Fog Cloud, ...) that can be
## spawned onto the battlefield. BG3's two kinds are one resource with a
## shape: a SURFACE is a flat disc on the ground, a CLOUD a sphere that
## can hang in the air (see shape). Everything else — the status, the
## lifetime, the world it lives in — is the same either way — the world-anchored counterpart to
## StatusEffect (which is unit-anchored). Create instances as .tres files,
## assign to a SpawnSurfaceEffect on an ability with AreaTargeting (see
## that effect's header for why radius isn't a field here).
##
## What a surface DOES to a unit standing in it is deliberately just an
## existing StatusEffect, not a new bespoke mechanic — "standing in Fire"
## is "has the Burning status while inside, same as being lit on fire any
## other way." This reuses StatusManager/StatusBehavior entirely; a
## surface only decides WHO gets the status and for how long the surface
## itself persists, never what the status actually does once applied.
##
## Affects every unit inside regardless of faction — deliberately no
## affects_hostiles/affects_allies split like AreaDamageEffect has. A
## surface is an environmental hazard, not an attack; your own Fire patch
## burning your own units standing in it is the point, not a bug to guard
## against.

## What a surface is made of, for combos (see element, SurfaceReaction).
## Kept apart from damage's WoundType, which has no cold or lightning.
## SHADOW is never laid as a patch: shade is worked out where it's asked
## for (Shadows), and SurfaceManager.element_at answers for it.
enum Element { NONE, FIRE, COLD, WATER, LIGHTNING, SHADOW }

@export var surface_name: String = "Surface"
## How many ROUNDS (a full pass through turn order — see
## CombatManager.round_started) this surface persists before expiring on
## its own. -1 means permanent — it never ages out via round tick and has
## to be cleared some other way (a future dispel effect, say).
@export var duration_rounds: int = 3
## Painted into the level, not cast: a river or pond. Nothing landing
## or touching it changes it (lightning, frost, fire, grease all pass it
## by), it never ages, and clearing the ground leaves it. Laid at load by
## SurfaceManager.lay_fixed. Give it duration_rounds -1.
@export var fixed: bool = false
## A maintained spell's cloud (Darkness, Fog Cloud, the walls): a cast
## by a unit then never runs out, and stands for as long as its caster
## pays this upkeep, billed once a round the way FpDrainBehavior bills
## for a maintained status (its keep_up). It goes all at once when they
## can't pay, are gone, dead or Downed, or end it from their portrait
## (MaintainedSpell). A cloud only; null for one that just runs out.
@export var upkeep: FpDrainBehavior
## Shown on the caster's portrait while they maintain it (upkeep).
@export var icon: Texture2D

enum Shape {
	DISC,   ## spilled over the ground's SurfaceGrid cells within the radius, merging with its own kind (Grease)
	SPHERE, ## CloudGrid cubes flooded out from the center within the radius, stopped by walls; may be in the air (Fog)
	WALL,   ## CloudGrid cubes standing along a line on the ground, wall_height tall (Wall of Fire; LineTargeting)
}
@export var shape: Shape = Shape.DISC
## How tall a SPHERE stands against its width: below 1 it is squashed
## into a flat ellipsoid, the way fog lies low and spreads wide. The
## radius is its half-width.
@export var height_scale: float = 1.0
## How tall a WALL stands from the ground, in meters; and a cloud that
## rises off the ground in a reaction (steam off water, see
## SurfaceReaction.becomes) stands as tall over the cells it rose from.
@export var wall_height: float = 4.0
## How far either side of its line a WALL's cubes reach, across the
## ground, in metres (SurfaceManager._within_wall). 0.75 is Wall of
## Fire's 1.5 m band; Wall of Water is a thin sheet (0.2: one or two
## cubes, enough that a diagonal line's cubes still touch face to face).
@export var wall_half_thickness: float = 0.75
## A ground surface (a DISC) left on the floor where this one runs out:
## for a cloud, under its cubes as they run out, where they touched it
## (Wall of Fire's burning ground); for a ground surface, on its own
## cells as they run out (electrified water settling back into water).
## Not when it is cleared or taken over, only when its time is up.
@export var leaves_behind: Surface
## Lays leaves_behind under the cubes touching the floor the moment the
## cloud rises, lasting while it stands and its own rounds after, rather
## than only as it runs out. A unit in both is still set burning once:
## SurfaceManager rolls each status once, and of a group only the
## strongest (StatusEffect.group).
@export var lays_ground_under: bool = false
## Each applied to a unit the MOMENT it physically enters the surface — a
## DISC's cells under its footprint, a SPHERE's cubes around its body
## (see SurfaceManager._process) — punishes the actual
## movement decision, mid-turn, rather than waiting for a turn boundary —
## and again at the START of any turn a unit is still standing inside it
## (see SurfaceManager._on_turn_started), which is what keeps it applied
## turn after turn for someone who just stands there without triggering
## a fresh entry event. As many as it likes: electrified steam both
## blinds and shocks. Left empty, the surface exists visually but does
## nothing mechanically.
@export var status_effects: Array[StatusEffect] = []

## The status lasts only while the unit is inside: it comes off when
## they leave (or the area goes) unless another such area still holds
## them. Fog's Blinded. Off, it runs its own duration like Grease's
## Slipped.
@export var status_only_inside: bool = false

@export_group("Reactions")
## What this surface is made of, for combos with what's already on the
## ground (see SurfaceReaction): Fire is FIRE, Ice COLD, Water WATER.
## Grease is NONE: it doesn't do anything to other surfaces, it is
## something fire does something to (its reactions).
@export var element: Element = Element.NONE
## What happens to this surface when one of an element lands on it,
## one entry per element. An element not listed simply takes the cells
## over.
@export var reactions: Array[SurfaceReaction] = []

@export_group("Sight")
## Blocks every sight line that passes through it — into, out of, or
## across (BG3's Fog Cloud). Read by LineOfSight, so ranged targeting,
## AoE aiming and detection all see the same wall.
@export var blocks_sight: bool = false
## It is darkness (Darkness, not Fog): a unit with Dark Vision sees
## through it and is not given its status inside.
@export var dark_vision_sees_through: bool = false

@export_group("Movement")
## Multiplies the BUDGET cost (not the visual walking speed) of
## physically crossing this surface — 2.0 means every meter walked
## through it costs 2 meters of move_remaining, the standard "difficult
## terrain" rule most tactics games use. 1.0 (the default) means no
## effect at all. Read via SurfaceManager.movement_cost_multiplier_at,
## which RoutePlanner.plan samples DURING route planning itself (see
## that function's cost_sampler param) — baked into the plan up front
## rather than applied separately during the real walk, which is what
## guarantees the movement preview and the actual move can never
## disagree about it.
@export var movement_cost_multiplier: float = 1.0
## A cloud that stops walkers: routes go round its cubes the way they go
## round a wall (Frozen Wall of Water), through a barrier SurfaceManager
## keeps over them. Only walking: sight and shots still follow
## blocks_sight and ranged_penalty.
@export var blocks_movement: bool = false
## Above 0, a blocks_movement cloud's barrier is also a thing that can be
## hit and broken (a Frozen Wall of Water's section of ice, 5e: 15 HP per
## 5-foot section): each patch's barrier is an InteractableProp with a
## Breakable of this many HP, solid to shots as well as walkers (sight
## still passes). Broken, the patch's cubes all go at once and nothing
## flows back in. Its name, injury and debris colour below.
@export var barrier_hp: int = 0
@export var barrier_name: String = ""
@export var barrier_injury: InjuryPreset
@export var barrier_debris_color: Color = Color(0, 0, 0, 0)

@export_group("Ranged")
## Added to the to-hit number of a ranged attack whose shot line passes
## through this surface (negative = harder), once per shot however many
## cubes it crosses: the worst surface on the line counts. A cloud or
## wall you can see through but that still deflects shots (Wall of
## Water). Read via SurfaceManager.ranged_penalty_between.
@export var ranged_penalty: int = 0
## ranged_penalty counts only against ranged weapon attacks (a bow, a
## gun: a gear row of Kind RANGED), not ranged spells (Wall of Water,
## 5e: "ranged weapon attacks that pass through the wall"). Read via
## SurfaceManager.ranged_penalty_between's weapon argument.
@export var ranged_penalty_weapons_only: bool = false

@export_group("Visual")
## Persistent looping visual instantiated once when the surface spawns
## and freed when it expires (see SurfaceManager.spawn), drawn to the surface's cells or cubes —
## deliberately distinct from VfxEffect/VfxStep, which model a one-shot
## sequence that plays to completion and is done; a surface's ambient
## look instead needs to just sit there for the surface's entire
## lifetime. Any scene works as long as it doesn't try to free itself —
## SurfaceManager owns that.
@export var ambient_scene: PackedScene

@export_group("Spawn/Expire FX")
## Optional one-shot VFX/SFX for the instant the surface appears or
## expires — reuses VfxEffect/SfxCue exactly like every other one-shot
## moment in the project (Ability's cast_vfx, StatusEffect's apply/
## remove FX, ...).
@export var spawn_vfx: VfxEffect
@export var spawn_sfx: SfxCue
@export var expire_vfx: VfxEffect
@export var expire_sfx: SfxCue


## This surface's reaction to one of `incoming` landing on it, or null.
func reaction_to(incoming: Element) -> SurfaceReaction:
	if incoming == Element.NONE:
		return null
	for reaction in reactions:
		if reaction and reaction.element == incoming:
			return reaction
	return null


func describe() -> String:
	var lines: PackedStringArray = [surface_name]
	for effect in status_effects:
		lines.append("Applies %s while standing in it" % effect.status_name)
	return "\n".join(lines)


## A magical darkness: a sight-blocking cloud Dark Vision sees through (fog
## blocks sight too, but Dark Vision doesn't help there). Shadows treats
## one as shade, sun or no sun.
func is_darkness() -> bool:
	return blocks_sight and dark_vision_sees_through
