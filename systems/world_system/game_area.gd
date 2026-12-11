class_name GameArea
extends Node3D
## Base class for an ordinary loadable area (test_arena, test_area_2,
## cathedral_of_shadows, and any future one) — names the duck-typed
## contract WorldManager already documents (get_base_mode()/
## spawns_party()/get_spawn_point()/get_tactical_camera(), see
## world_manager.gd's own header) as real defaults instead of something
## every new area's script has to reimplement or copy from an existing
## one. A scene with no unique behavior at all needs THIS SCRIPT directly
## attached and nothing else — no per-area .gd file required.
##
## The overworld extends this too (see overworld.gd), overriding only
## get_base_mode()/spawns_party() — same "one shared contract" reasoning
## AreaDefinition itself already applies to the DATA side of an area; this
## is the BEHAVIOR side of the same decision.
##
## Deliberately defines NO _ready() — a base _ready() would silently do
## nothing whenever a subclass override forgot to call super(), a trap
## every future area script would have to remember to avoid. Every method
## here is instead resolved lazily, on call, so there's nothing a
## subclass can fail to invoke.
##
## Exports are real node references (editor-pickable, rename-safe — same
## reasoning AreaDefinition.world_scene's own doc comment gives for using
## a PackedScene reference over a path string), not node NAMES the way a
## data file would have to use. The name-based fallbacks below exist so
## every scene authored before this class existed keeps working with zero
## edits: "PartySpawnPoint" and "Start" are exactly the two names
## test_arena.tscn/overworld.tscn already use.

## Optional override — set this in the Inspector when a scene's Camera3D
## isn't reliably the only/first one, or needs picking explicitly.
## Falls back to the first Camera3D found under this node that renders
## into this world's own viewport (see _find_first_camera).
@export var tactical_camera: Camera3D
## Optional override for the fallback spawn point (see get_spawn_point()
## below) — falls back to a node literally named "PartySpawnPoint" or
## "Start" when unset, so this only needs setting if a scene uses neither
## name.
@export var party_spawn_point: Node3D

@export_group("Staged moments")
## A cutscene .tscn (root CinematicStage), played the FIRST time the
## player arrives here and never again — the flag that remembers it is
## derived from the area's own id, so nothing has to be authored twice or
## kept in step.
##
## Data, not behaviour: this area declares what it wants shown, and
## CinematicCues is what notices and asks the director for it. An area
## should no more know how to run a camera than it knows how to run a
## conversation.
@export var entry_scene: PackedScene
## Played when a fight starts here. Optional, and null — nothing — is the
## right default: most fights should simply begin.
@export var combat_intro_scene: PackedScene


## The cutscene arriving here is about to play, or null. Asked by what has
## to get ready before a scene starts and cannot wait for it to - the music,
## which on arrival would otherwise start the area's own piece and could not
## take it back. The entry_scene until it has played; an area that stages its
## own arrival says so by overriding this.
func arrival_scene() -> PackedScene:
	if entry_scene == null:
		return null
	var area: AreaDefinition = WorldManager.area_of(self)
	if area == null or FlagManager.has_flag(CinematicCues.ENTRY_FLAG_PREFIX + String(area.id)):
		return null
	return entry_scene


func get_base_mode() -> GameMode.Mode:
	return GameMode.Mode.EXPLORATION


func spawns_party() -> bool:
	return true


## Whether units path through this world, so its grid is worth baking on load.
func needs_navigation() -> bool:
	return true


func get_tactical_camera() -> Camera3D:
	if tactical_camera:
		return tactical_camera
	return _find_first_camera(self)


## Resolves by name against this scene's own children first (recursive —
## an exit's own ArrivalPoint/a door's own name can sit at any depth), so
## every authored spawn/arrival point Just Works by name with no other
## wiring. Falls back to party_spawn_point, then to a node named
## "PartySpawnPoint" or "Start" (whichever this scene actually has), then
## null — see WorldManager._resolve_spawn_point()'s own comment for why a
## null here degrades to "spawn at world origin" instead of a hard error.
func get_spawn_point(spawn_point_name: StringName) -> Node3D:
	if spawn_point_name != &"":
		# A path from this scene first (a derived back-link is one), then a
		# name at any depth.
		var found := get_node_or_null(NodePath(String(spawn_point_name))) as Node3D
		if not found:
			found = find_child(String(spawn_point_name), true, false) as Node3D
		if found:
			return found

	if party_spawn_point:
		return party_spawn_point

	var named := find_child("PartySpawnPoint", true, false) as Node3D
	if named:
		return named
	return find_child("Start", true, false) as Node3D


## Never descends into a nested Viewport: a camera in there renders that
## viewport, not the world, so making it current changes nothing the
## player sees. Terrain3D keeps one (Terrain3D/MouseViewport/MouseCamera,
## for mouse picking) ahead of the CRPGCamera in the quarry's tree; picking
## it left the world view on the cinematic camera, parked at the origin
## looking at the horizon, after every entry into the quarry.
func _find_first_camera(node: Node) -> Camera3D:
	for child in node.get_children():
		if child is Camera3D:
			return child
		if child is Viewport:
			continue
		var found: Camera3D = _find_first_camera(child)
		if found:
			return found
	return null
