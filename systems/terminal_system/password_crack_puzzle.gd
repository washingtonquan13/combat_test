class_name PasswordCrackPuzzle
extends RefCounted
## The rules of PASSCRACK.EXE, with no window: the password, the pool of
## letter tiles it is spelled from, and the tries so far. PasswordCrack
## draws it and takes the clicks.
##
## The pool is the password's letters, each as often as the password has
## it, plus decoys: letters the password doesn't have. So a try can never
## hold more of a letter than the password does, and every tile's mark is
## plain. A try is any arrangement of tiles; there is no dictionary.
##
## Marks are the usual two passes: RIGHT where the letter is in its place,
## then ELSEWHERE for each other letter the password still has unmatched,
## and NONE for the rest.

enum Mark { NONE, ELSEWHERE, RIGHT }

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const DIGITS := "0123456789"

## The password, upper case.
var answer := ""
## The tiles, shuffled: one letter each.
var pool: PackedStringArray = []
var attempts := 6
var tries: PackedStringArray = []
## One Mark per letter of each try.
var marks: Array[PackedByteArray] = []


func generate(rng: RandomNumberGenerator, password: String, rules: PasswordCrackRules) -> void:
	answer = password.to_upper()
	attempts = maxi(rules.attempts, 1)
	tries.clear()
	marks.clear()
	pool.clear()
	for letter in answer:
		pool.append(letter)
	# Decoys come from the password's own alphabet, so they don't stand out.
	var others: PackedStringArray = []
	var alphabet := LETTERS
	for letter in answer:
		if DIGITS.contains(letter):
			alphabet += DIGITS
			break
	for letter in alphabet:
		if not answer.contains(letter):
			others.append(letter)
	for i in range(others.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var held := others[i]
		others[i] = others[j]
		others[j] = held
	for i in mini(rules.decoys, others.size()):
		pool.append(others[i])
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var held := pool[i]
		pool[i] = pool[j]
		pool[j] = held


## Marks `guess` against `against`, two passes.
static func score(guess: String, against: String) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(guess.length())
	var left := {}
	for i in guess.length():
		if i < against.length() and guess[i] == against[i]:
			out[i] = Mark.RIGHT
		elif i < against.length():
			left[against[i]] = int(left.get(against[i], 0)) + 1
	for i in guess.length():
		if out[i] == Mark.RIGHT:
			continue
		if int(left.get(guess[i], 0)) > 0:
			out[i] = Mark.ELSEWHERE
			left[guess[i]] = int(left[guess[i]]) - 1
	return out


## Can `guess` be laid from the pool, and fill the password's length?
func can_try(guess: String) -> bool:
	if guess.length() != answer.length() or is_over():
		return false
	var left := {}
	for letter in pool:
		left[letter] = int(left.get(letter, 0)) + 1
	for letter in guess:
		if int(left.get(letter, 0)) <= 0:
			return false
		left[letter] = int(left[letter]) - 1
	return true


## Spends a try and marks it; empty if it can't be tried.
func try_guess(guess: String) -> PackedByteArray:
	guess = guess.to_upper()
	if not can_try(guess):
		return PackedByteArray()
	var mark := score(guess, answer)
	tries.append(guess)
	marks.append(mark)
	return mark


func is_solved() -> bool:
	return not tries.is_empty() and tries[tries.size() - 1] == answer


func attempts_left() -> int:
	return attempts - tries.size()


func is_over() -> bool:
	return is_solved() or attempts_left() <= 0


## What the tries so far say of `letter`: the best mark it has had, or -1
## if it hasn't been tried.
func known(letter: String) -> int:
	var best := -1
	for t in tries.size():
		for i in tries[t].length():
			if tries[t][i] == letter:
				best = maxi(best, marks[t][i])
	return best
