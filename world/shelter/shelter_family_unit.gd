class_name ShelterFamilyUnit
extends Node3D
## One standard shelter family home, two bedrooms off a living room. Every
## family home on every floor is this scene, the way every single room is
## a ShelterRoom. Inside it is INTERIOR wide (x) by deep (z) and 3 m high:
## the living room in the middle (LIVING_WIDTH; a counter, a table, four
## chairs and a shelf), the parents' bedroom west of it (a double bed and a
## wardrobe) and the children's east (two single beds and a chest). Each
## bedroom opens off the living room through a doorway at its front corner,
## with no door. The one way in is the SlidingDoor ($Door) in the middle of
## the front wall.
##
## It shares ShelterRoom's frame: the origin is the middle of the front
## wall at floor level, the home runs toward +z, its back is the floor's
## own wall, and it has its own side walls. So homes and rooms in a row
## sit half of each one's pitch apart (PITCH here, ShelterRoom.ROOM_PITCH
## there) and line up front and back. A floor gives each home's door its
## own persistent_id.

const INTERIOR := Vector2(17.0, 6.5)
const LIVING_WIDTH := 7.0
const PITCH := 17.6
