extends AiTestCase
## Every HEX_PATCH dump can be solved inside the trace: across many seeds
## and the rule extremes, undoing the scramble (solution_swaps, then an
## INJECT at the plant when needs_inject) through the puzzle's own legal
## moves builds the target, and costs no more than half the trace.


func run() -> void:
	var rule_sets: Array[HexPatchRules] = []
	for length in [2, 4, 8]:
		for charges in [0, 2]:
			var rules := HexPatchRules.new()
			rules.sequence_length = length
			rules.inject_charges = charges
			rules.locked_byte_count = 60
			rule_sets.append(rules)
	var failures := 0
	var injected := 0
	for rules in rule_sets:
		for seed_value in 100:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			var puzzle := HexPatchPuzzle.new()
			puzzle.generate(rng, rules)
			var legal := puzzle.find_match() == -1
			for pair in puzzle.solution_swaps:
				legal = puzzle.swap(pair.x, pair.y) and legal
			if puzzle.needs_inject:
				injected += 1
				legal = puzzle.inject(puzzle.plant) and legal
			if not legal or puzzle.find_match() == -1 \
					or puzzle.solution_cost(rules) > HexPatchPuzzle.MAX_SOLUTION_SHARE:
				failures += 1
	check("600 dumps all solve inside the trace (%d failed)" % failures, failures == 0)
	check("some of them need INJECT (%d)" % injected, injected > 0)
