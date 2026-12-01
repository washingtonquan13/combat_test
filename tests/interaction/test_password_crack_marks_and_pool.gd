extends AiTestCase
## PASSCRACK.EXE's rules: a try is marked in two passes, so a repeated
## letter is only yellow as often as the password still has it; and the
## pool is exactly the password's letters plus decoys it doesn't have.


func run() -> void:
	var M := PasswordCrackPuzzle.Mark
	check("a repeated letter is yellow only as often as the password has it spare",
			PasswordCrackPuzzle.score("IIIBBBB", "BISCUIT")
			== PackedByteArray([M.ELSEWHERE, M.RIGHT, M.NONE, M.ELSEWHERE, M.NONE, M.NONE, M.NONE]))
	check("a right letter isn't also counted elsewhere",
			PasswordCrackPuzzle.score("TTTTTTT", "BISCUIT")
			== PackedByteArray([M.NONE, M.NONE, M.NONE, M.NONE, M.NONE, M.NONE, M.RIGHT]))

	var rules := PasswordCrackRules.new()
	var pools_right := true
	for seed_value in 50:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var puzzle := PasswordCrackPuzzle.new()
		puzzle.generate(rng, "biscuit", rules)
		var left := "BISCUIT"
		var decoys := 0
		for letter in puzzle.pool:
			var at := left.find(letter)
			if at != -1:
				left = left.erase(at)
			elif "BISCUIT".contains(letter):
				pools_right = false
			else:
				decoys += 1
		pools_right = pools_right and left.is_empty() and decoys == rules.decoys
	check("the pool is the password's letters and %d decoys" % rules.decoys, pools_right)
