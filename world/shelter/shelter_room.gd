class_name ShelterRoom
extends Node3D
## One standard shelter living room: every room on every floor is this
## scene, never walls fitted to the space left on a floor. Inside it is
## INTERIOR wide (x) by deep (z), 3 m high, with its own side walls and a
## front wall split around a SlidingDoor ($Door) 1.4 m wide. The origin is
## the middle of the front wall at floor level, and the room runs toward
## +z; its back is the floor's own wall, so a floor places a room with its
## front wall INTERIOR.y + 0.15 m from that wall. Two rooms side by side
## sit ROOM_PITCH apart (a 0.6 m party wall, each room's own side wall).
##
## A floor gives each room's door its own persistent_id and adds the
## room's furnishings past the bed and chair (a PC) as children of the room.

const INTERIOR := Vector2(6.0, 5.0)
const ROOM_PITCH := 6.6
