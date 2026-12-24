class_name SpelledLine
extends RefCounted
## What the mouth does while a line with no recording is said, worked out
## from its spelling.
##
## Letters are read as sounds, sounds are given the time speech gives them,
## and each is one slow movement of the mouth that overlaps its neighbours.
## The rules are those of JALI (Edwards et al., SIGGRAPH 2016, section 4.2):
## a shape begins 120 ms before its sound and takes 120 ms to go; lips drawn
## together begin earlier, end later and take over from their neighbours; the
## tongue's sounds leave the lips to the vowels round them; lips meet for m, b
## and p whatever else is going on; and only a stressed vowel opens wide.

## In the order they win over each other.
enum Kind { LIPS_MEET, TEETH_ON_LIP, ROUND, HISS, TONGUE, VOWEL }

## Seconds a shape takes to form before its sound, and to go after it.
const FORMS: float = 0.12
const FORMS_ROUND: float = 0.15
## The share of a sound its shape is held for.
const HELD: float = 0.75
const COMMA: float = 0.22
const FULL_STOP: float = 0.42
## How far a vowel goes: stressed, unstressed, and in a word said in passing.
const STRESSED: float = 1.0
const PLAIN: float = 0.6
const PASSING: float = 0.38
## Sounds before a pause are drawn out by this.
const DRAWN_OUT: float = 1.35

## Spelling to sounds, longest first. A sound is a key of SOUNDS.
const SPELLINGS: Dictionary = {
	"tion": "sh uh n", "sion": "sh uh n", "ough": "oh", "augh": "aw", "eigh": "ay",
	"igh": "ah ee", "tch": "ch", "dge": "ch", "sch": "s k",
	"th": "th", "sh": "sh", "ch": "ch", "ph": "f", "wh": "w", "ck": "k", "ng": "k", "qu": "k w", "kn": "n", "wr": "r",
	"ee": "ee", "ea": "ee", "ie": "ee", "ei": "ay", "ey": "ee", "ai": "ay", "ay": "ay",
	"oo": "oo", "ou": "ah oo", "ow": "oh", "oa": "oh", "oi": "oh ee", "oy": "oh ee",
	"au": "aw", "aw": "aw", "ew": "oo", "ue": "oo", "ar": "ah r", "or": "aw r", "er": "er", "ir": "er", "ur": "er",
	"a": "a", "e": "eh", "i": "ih", "o": "o", "u": "uh",
	"b": "b", "p": "b", "m": "b", "f": "f", "v": "f", "w": "w", "r": "r",
	"s": "s", "z": "s", "x": "k s", "j": "ch",
	"t": "t", "d": "t", "l": "l", "n": "n", "k": "k", "g": "k", "c": "k", "q": "k", "h": "h",
}
## Sound: [viseme, kind, seconds it lasts, how far it goes].
const SOUNDS: Dictionary = {
	"ah": ["viseme_aa", Kind.VOWEL, 0.12, 1.0], "a": ["viseme_aa", Kind.VOWEL, 0.11, 0.85],
	"uh": ["viseme_aa", Kind.VOWEL, 0.08, 0.55], "eh": ["viseme_E", Kind.VOWEL, 0.1, 0.85],
	"ay": ["viseme_E", Kind.VOWEL, 0.14, 0.9], "ih": ["viseme_I", Kind.VOWEL, 0.08, 0.7],
	"ee": ["viseme_I", Kind.VOWEL, 0.12, 0.9], "o": ["viseme_O", Kind.VOWEL, 0.11, 0.8],
	"aw": ["viseme_O", Kind.VOWEL, 0.13, 0.95], "er": ["viseme_RR", Kind.VOWEL, 0.11, 0.6],
	"oh": ["viseme_O", Kind.ROUND, 0.14, 0.9], "oo": ["viseme_U", Kind.ROUND, 0.12, 0.9],
	"w": ["viseme_U", Kind.ROUND, 0.07, 0.75], "sh": ["viseme_CH", Kind.ROUND, 0.1, 0.65],
	"ch": ["viseme_CH", Kind.ROUND, 0.1, 0.65], "r": ["viseme_RR", Kind.TONGUE, 0.06, 0.4],
	"b": ["viseme_PP", Kind.LIPS_MEET, 0.075, 1.0], "f": ["viseme_FF", Kind.TEETH_ON_LIP, 0.085, 0.95],
	"s": ["viseme_SS", Kind.HISS, 0.09, 0.6], "th": ["viseme_TH", Kind.TONGUE, 0.06, 0.45],
	"t": ["viseme_DD", Kind.TONGUE, 0.055, 0.3], "l": ["viseme_nn", Kind.TONGUE, 0.055, 0.35],
	"n": ["viseme_nn", Kind.TONGUE, 0.06, 0.3], "k": ["viseme_kk", Kind.TONGUE, 0.065, 0.3],
	"h": ["", Kind.TONGUE, 0.04, 0.0],
}
## How much of everything else a shape at its height pushes aside. The tongue
## needs the jaw nearer, which is what parts one syllable from the next.
const PUSHES: Dictionary = {Kind.LIPS_MEET: 1.0, Kind.TEETH_ON_LIP: 0.85, Kind.HISS: 0.6, Kind.ROUND: 0.7,
		Kind.TONGUE: 0.45}
const IN_PASSING: String = " a an the of to in on at by for from with and or but nor if as is are was were be been am do does did has have had will would can could shall should may might must i me my you your he him his she her it its we us our they them their this that there than then so no not "
## Openings that leave the weight of a word to what follows.
const LIGHT_STARTS: Array[String] = ["re", "de", "be", "un", "in", "im", "ex", "con", "com", "pre", "pro", "dis", "mis", "en", "ap", "at", "ac"]

## One entry for each movement: when it begins, is at its height, starts to go
## and is gone, in seconds.
var _begins := PackedFloat32Array()
var _full := PackedFloat32Array()
var _goes := PackedFloat32Array()
var _gone := PackedFloat32Array()
var _shapes := PackedStringArray()
var _weights := PackedFloat32Array()
var _kinds := PackedInt32Array()
var _length: float = 0.0


func _init(text: String) -> void:
	# [sound, weight, seconds], or ["", 0, seconds] for a pause.
	var said: Array = []
	for piece: RegExMatch in RegEx.create_from_string("[\\p{L}\\p{N}'’]+|[,;:—–.!?…]+").search_all(text.to_lower()):
		var word: String = piece.get_string().replace("'", "").replace("’", "")
		if word == "":
			continue
		if word[0] in ",;:—–.!?…":
			_draw_out(said)
			said.append(["", 0.0, COMMA if word[0] in ",;:—–" else FULL_STOP])
		else:
			_say(word, said)
	_draw_out(said)
	_move(said)


## The visemes at [param time] and how far each goes.
func mouth_at(time: float) -> Dictionary:
	var now: Array[int] = []
	var heights := PackedFloat32Array()
	for i in _shapes.size():
		if time <= _begins[i]:
			break # they are in order of beginning
		if time < _gone[i]:
			now.append(i)
			heights.append(smoothstep(_begins[i], _full[i], time) * (1.0 - smoothstep(_goes[i], _gone[i], time)))
	var mouth: Dictionary = {}
	for a in now.size():
		var shape: String = _shapes[now[a]]
		var goes: float = heights[a] * _weights[now[a]]
		for b in now.size():
			# Only a kind that comes first pushes, so that which of two gives
			# way never changes in the middle of a movement.
			if _shapes[now[b]] != shape and _kinds[now[b]] < _kinds[now[a]]:
				goes *= 1.0 - heights[b] * float(PUSHES[_kinds[now[b]]])
		mouth[shape] = maxf(mouth.get(shape, 0.0), goes)
	var total: float = 0.0
	for shape: String in mouth:
		total += mouth[shape]
	if total > 1.0:
		for shape: String in mouth:
			mouth[shape] /= total
	return mouth


func length() -> float:
	return _length


## Adds the sounds of one word.
func _say(word: String, said: Array) -> void:
	var spelled: String = word
	# A last e is silent when the word has another vowel.
	if word.length() > 3 and word.ends_with("e") and not word[-2] in "aeiou":
		spelled = word.left(-1)
	var sounds: PackedStringArray = []
	var i: int = 0
	while i < spelled.length():
		var letter: String = spelled[i]
		if letter == "y":
			sounds.append("ee" if i > 0 else "ih")
			i += 1
			continue
		if letter == "c" and i + 1 < spelled.length() and spelled[i + 1] in "eiy":
			sounds.append("s")
			i += 1
			continue
		var step: int = 1
		for size: int in [4, 3, 2, 1]:
			var part: String = spelled.substr(i, size)
			if part.length() == size and SPELLINGS.has(part):
				sounds.append_array(String(SPELLINGS[part]).split(" "))
				step = size
				break
		i += step
		# A doubled letter is said once.
		if i < spelled.length() and step == 1 and spelled[i] == letter and not letter in "aeiou":
			i += 1

	var passing: bool = IN_PASSING.contains(" %s " % word)
	var stress: int = 0
	if not passing and LIGHT_STARTS.any(func(start: String) -> bool: return word.length() > start.length() + 3 and word.begins_with(start)):
		stress = 1
	var vowels: Array[int] = []
	for k in sounds.size():
		if _opens(sounds[k]) and (k == 0 or not _opens(sounds[k - 1])):
			vowels.append(k)
	var weighty: int = vowels[mini(stress, vowels.size() - 1)] if vowels else -1
	for k in sounds.size():
		var sound: Array = SOUNDS[sounds[k]]
		var weight: float = sound[3]
		var seconds: float = sound[2]
		if _opens(sounds[k]):
			var strong: bool = not passing and (k == weighty or k == weighty + 1)
			weight *= STRESSED if strong else PASSING if passing else PLAIN
			seconds *= 1.25 if strong else 0.75
		elif passing and not sound[1] in [Kind.LIPS_MEET, Kind.TEETH_ON_LIP]:
			weight *= 0.7
		said.append([sounds[k], weight, seconds])


func _opens(sound: String) -> bool:
	return SOUNDS[sound][1] == Kind.VOWEL or sound in ["oh", "oo"]


## The end of a phrase is said more slowly than the rest of it.
func _draw_out(said: Array) -> void:
	for k in range(said.size() - 1, maxi(said.size() - 4, -1), -1):
		if said[k][0] == "":
			return
		said[k][2] *= DRAWN_OUT


## Turns sounds into movements.
func _move(said: Array) -> void:
	var starts := PackedFloat32Array()
	var now: float = FORMS_ROUND # room for the first shape to form
	for entry: Array in said:
		starts.append(now)
		now += entry[2]
	starts.append(now)
	_length = now + FORMS if said else 0.0
	var moves: Array = []
	for k in said.size():
		var name: String = said[k][0]
		if name == "" or SOUNDS[name][0] == "":
			continue
		var kind: Kind = SOUNDS[name][1]
		var from: float = starts[k]
		var to: float = starts[k + 1]
		var forms: float = FORMS
		if kind == Kind.ROUND:
			# Lips drawn together begin with the sound before and end with the one after.
			forms = FORMS_ROUND
			if k > 0 and _gives_way(said[k - 1][0]):
				from = starts[k - 1]
			if k + 1 < said.size() and _gives_way(said[k + 1][0]):
				to = starts[k + 2]
		elif kind == Kind.VOWEL and k + 1 < said.size() and said[k + 1][0] != "" \
				and SOUNDS[said[k + 1][0]][1] == Kind.TONGUE:
			to = lerpf(starts[k + 1], starts[k + 2], 0.4) # the tongue works behind lips that stay
		var goes: float = lerpf(from, to, HELD)
		moves.append([from - forms, from, goes, goes + forms, SOUNDS[name][0], said[k][1], kind])
	moves.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for move: Array in moves:
		_begins.append(move[0])
		_full.append(move[1])
		_goes.append(move[2])
		_gone.append(move[3])
		_shapes.append(move[4])
		_weights.append(move[5])
		_kinds.append(move[6])


## Whether a sound leaves its lips to a rounded neighbour.
func _gives_way(sound: String) -> bool:
	return sound != "" and SOUNDS[sound][1] == Kind.TONGUE
