class_name ShelterStairwell
extends Node3D
## A floor's stairwell: the shell of a standard ShelterRoom (INTERIOR, its
## own side walls, a SlidingDoor ($Door) in the middle of its front wall)
## with no furniture, and a STAIRS sign beside the door on the hall side.
## It sits in a row of rooms by the same frame and pitch, so its back is
## the floor's own wall.
##
## The floor places its StairsUp and StairsDown inside it as children of
## the floor, not of the stairwell, so their AreaExits and landings stay
## where WorldManager and every other floor look for them
## (StairsUp/ArrivalPoint). A floor gives the door its own persistent_id.
## A shut door keeps the party from the stairs (stairs_up.tres has reach).

const INTERIOR := ShelterRoom.INTERIOR
