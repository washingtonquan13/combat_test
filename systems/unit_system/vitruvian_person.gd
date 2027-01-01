extends Resource
## What one body-lab person brings to vitruvian_body.gd: the numbers for the helper bones and correction shapes, and the
## look of their eyes. Written by tools/body_lab/godot/bake_person.gd; never changed while the game runs.

## Whose face this is, by their folder's name, for a person made again in another body type: hair, beards and skin colours
## are kept by face. Empty is this one's own.
@export var face := ""
## How far a limb may point from a correction shape's own direction before the shape fades, in radians.
@export var width := 1.0
## Helper bones, as make_glb.py writes them: bone, parent, source, swing, half, twist, axis, head, push.
@export var helpers: Array[Dictionary] = []
## Correction shapes by limb: source, axis, dirs, inverse, shapes.
@export var fixes: Array[Dictionary] = []
## Soft areas that settle after the body (soft_body.gd): area, head, follow (bone -> share), amount. Written by rig/soft.py.
@export var soft: Array[Dictionary] = []
## Vitruvian's own eyes, for a face that was fitted to them (eye/eye_unit.gd); null has the eye from before, which the rest below is for.
@export var eyes: Resource
## Settings laid over the paid eye material, where that is installed.
@export var eye_settings := {}
## How strongly the irises glow, for eyes that do: the settings under "Look" in eye_glow.gd. Empty for ordinary eyes.
@export var eye_glow := {}
## What their face rests in while they fight: a name in FaceDriver.EXPRESSIONS, or empty for no change.
@export var fight_expression := &""
## Shading of the lids on each eyeball, Left and Right.
@export var lid_shade := {}
## The eyeball that the HumanShaders eye is drawn on where the paid one is not installed, Left and Right.
@export var plain_eyes := {}
@export var plain_eye_material: Material
