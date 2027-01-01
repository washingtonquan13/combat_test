extends Resource
## One face's eyes as worn_eyes.gd needs them: where they sit, how they look, and the face round each as its blend shapes move it.
## Everybody with this face shares it. Made by tools/body_lab/godot/new_eyes.gd; never changed while the game runs.

## Left and Right: the eye's middle, its size and its way ahead, in the space of the head's own node.
@export var places := {}
## "LeftWhite", "LeftWithin", "LeftSeen", "LeftShadow", "LeftTear" and the same on the right: the materials, with the face at rest.
@export var looks := {}
## The blend shapes that move the face near either eye, in the order of `starts` below.
@export var shapes: PackedStringArray = []
## Left and Right: `edge`, the points round the lids' opening, and what eye_follow.gd setup() takes, by its names.
@export var faces := {}
