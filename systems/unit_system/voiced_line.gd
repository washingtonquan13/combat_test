class_name VoicedLine
extends Resource
## A recorded line and what the mouth does while it plays.
##
## Made from the recording by tools/voice/bake_mouth.py, which listens for
## when each sound is said; not written by hand. FaceDriver.talk() plays it.

@export var audio: AudioStream
## When each key is reached, in seconds from the start of the recording.
@export var seconds: PackedFloat32Array
## The viseme at each key; "" is a mouth at rest.
@export var shapes: PackedStringArray
## How far the viseme goes at each key. A louder sound opens wider.
@export var weights: PackedFloat32Array


## The visemes at [param time], one sound melting into the next.
func mouth_at(time: float) -> Dictionary:
	var mouth: Dictionary = {}
	var next: int = seconds.bsearch(time, false)
	if next == 0 or next >= seconds.size():
		return mouth
	var share: float = smoothstep(seconds[next - 1], seconds[next], time)
	for key: Array in [[next - 1, 1.0 - share], [next, share]]:
		var shape: String = shapes[key[0]]
		if shape != "":
			mouth[shape] = mouth.get(shape, 0.0) + weights[key[0]] * key[1]
	return mouth


## How long the line lasts: the recording, or the mouth if that runs on.
func length() -> float:
	var mouth: float = seconds[-1] if not seconds.is_empty() else 0.0
	return maxf(mouth, audio.get_length()) if audio else mouth
