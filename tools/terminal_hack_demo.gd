extends "res://tools/terminal_demo.gd"
## Recorded walkthrough of terminal hacking — NOT a test. Sets the
## quartermaster terminal (an Average lock) down in test_arena with the
## hero at Hacking 13, and hacks it with real arrow and Enter presses on a
## fixed dump: a wrong guess, a bracket pair, the password, the menu. Then
## a second terminal is locked out for good, a walk-away mid-hack is shown
## to give the attempts back, and a Very hard lock refuses the hero.
##
## Set TERMINAL_SNAPS=<dir> to also save stills of each step there.

const HackTerminalScene: PackedScene = preload("res://systems/terminal_system/hack_terminal.tscn")
const HACKING: Skill = preload("res://data/skills/hacking.tres")
## Fixed dumps, so the recording is the same every run.
const SEED_BREAK := 7
const SEED_LOCK := 11
const HERO_HACKING := 13

var _page: TerminalScreen


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	var hero: Unit = PartyManager.leader
	SelectionManager.select(hero)
	_give_hacking(hero, HERO_HACKING)
	print("hero Hacking %d" % TerminalHack.skill_of(hero))
	_check("the hero has Hacking %d" % HERO_HACKING, TerminalHack.skill_of(hero) == HERO_HACKING)

	var terminal := _place(SEED_BREAK)
	await _wait(1.0)
	_say("Sit down at a locked terminal: the memory dump")
	await _sit(terminal)
	await _wait(1.0)
	var run: TerminalHackRun = terminal._hack_run
	_check("the dump is up, not the menu", run != null and page_text(terminal).contains("ENTER PASSWORD"))
	_check("four attempts", run.attempts == 4)
	_check("Hacking 13 on an Average lock hides 13 words", run.words.size() == 13)
	_check("Average words are 8-9 letters", run.password.length() in [8, 9])
	print("password ", run.password)
	await _snap("hack_0_dump")

	_say("Arrows move the cursor; a word lights up whole")
	for key: Key in [KEY_RIGHT, KEY_RIGHT, KEY_RIGHT, KEY_DOWN, KEY_DOWN, KEY_RIGHT, KEY_RIGHT]:
		await _key(key, 0.18)
	await _wait(0.4)

	_say("A wrong guess: denied, and how many letters sit right")
	var dud := _alive_dud(run, true)
	await _walk_to(run, run.words[dud].start)
	await _wait(0.5)
	await _snap("hack_1_hover")
	await _key(KEY_ENTER, 1.0)
	_check("a wrong guess costs an attempt", run.attempts == 3)
	_check("the log gives the likeness", "".join(run.log_lines).contains("MATCH %d/%d" % [
			TerminalHackRun.likeness(run.words[dud].word, run.password), run.password.length()]))
	_check("the denied word stays in the dump", run.words[dud].alive and run.words[dud].tried)
	await _snap("hack_2_denied")

	_say("A bracket pair with only symbols between: a dud goes, or the tries come back")
	var pair := _pair(run)
	_check("the dump has a usable bracket pair", pair >= 0)
	if pair >= 0:
		await _walk_to(run, pair)
		await _wait(0.5)
		await _snap("hack_3_pair_hover")
		var alive_before := _alive_count(run)
		await _key(KEY_ENTER, 1.0)
		var log_text := "".join(run.log_lines)
		_check("the pair removed a dud or reset the tries",
				(log_text.contains("DUD CLEARED") and _alive_count(run) == alive_before - 1)
				or (log_text.contains("TRIES RESET") and run.attempts == 4))
		_check("the spent pair is dots", run.cells[pair] == TerminalHackRun.FILL)
		await _snap("hack_4_pair_spent")

	_say("One more wrong guess, then the password")
	var dud2 := _alive_dud(run, true)
	if dud2 >= 0:
		await _walk_to(run, run.words[dud2].start)
		await _wait(0.4)
		await _key(KEY_ENTER, 1.0)
	var answer := _password_index(run)
	await _walk_to(run, run.words[answer].start)
	await _wait(0.6)
	await _key(KEY_ENTER, 0.3)
	_check("the password is accepted", run.stage == TerminalHackRun.Stage.GRANTED)
	_check("the break is recorded", terminal.hack.is_hacked())
	await _snap("hack_5_accepted")
	await _wait(2.2)
	_check("the menu opens after the break", page_text(terminal).contains("STOREROOM MANIFEST"))
	await _snap("hack_6_menu")
	await _key(KEY_ENTER, 1.5)
	_check("its entries open", page_text(terminal).contains("NIGHT SHIFT"))
	await _snap("hack_7_entry")
	await _press_and_settle_escape()

	_say("Back again: broken once, it opens straight to the menu")
	await _sit(terminal)
	await _wait(0.8)
	_check("no dump the second time", terminal._hack_run == null and page_text(terminal).contains("STOREROOM MANIFEST"))
	await _press_and_settle_escape()
	terminal.queue_free()

	_say("A second terminal: walking away gives the attempts back")
	var second := _place(SEED_LOCK)
	await _wait(0.6)
	await _sit(second)
	await _wait(1.0)
	run = second._hack_run
	await _guess_wrong(run)
	_check("one attempt spent", run.attempts == 3)
	await _press_and_settle_escape()
	await _sit(second)
	await _wait(1.0)
	run = second._hack_run
	_check("a new sitting has its attempts back", run != null and run.attempts == 4)
	_check("and the lock is not marked", not second.hack.is_locked())

	_say("Four wrong guesses lock it out for good")
	for n in 3:
		await _guess_wrong(run)
	_check("one attempt left warns", page_text(second).contains("LAST TRY"))
	await _snap("hack_8_last_try")
	await _guess_wrong(run)
	_check("the last miss locks the run", run.stage == TerminalHackRun.Stage.LOCKED)
	_check("the lockout is recorded", second.hack.is_locked())
	await _snap("hack_9_locked_out")
	await _wait(2.2)
	_check("then the locked page", page_text(second).contains("TERMINAL LOCKED") and second._hack_run == null)
	await _snap("hack_10_locked_page")
	await _press_and_settle_escape()
	await _sit(second)
	await _wait(0.8)
	_check("still locked on the next sitting", page_text(second).contains("TERMINAL LOCKED"))
	await _press_and_settle_escape()
	second.queue_free()

	_say("A Very hard lock: Hacking 13 is not enough")
	var third := _place(-1)
	third.hack.tier = TerminalHack.Tier.VERY_HARD
	await _wait(0.6)
	await _sit(third)
	await _wait(1.0)
	_check("no dump for an unskilled hacker", third._hack_run == null)
	_check("the page names the lock", page_text(third).contains("PASSWORD REQUIRED") and page_text(third).contains("VERY HARD"))
	await _snap("hack_11_too_hard")
	await _wait(1.0)
	await _key(KEY_ENTER, 1.2)
	_check("Enter on the notice logs off", Terminal.active == null)

	print("DEMO RESULT: %d/%d passed" % [_passed, _passed + _failed.size()])
	for what in _failed:
		print("  failed: ", what)
	get_tree().quit()


func _place(rng_seed: int) -> Terminal:
	var hero: Unit = PartyManager.leader
	var terminal: Terminal = HackTerminalScene.instantiate()
	terminal.hack_seed = rng_seed
	WorldManager.spawn_parent().add_child(terminal)
	terminal.global_position = hero.global_position + Vector3(-2.5, 0.0, 0.0)
	terminal.look_at(hero.global_position, Vector3.UP, true)
	return terminal


## Trains (or retrains) the unit's Hacking up to level.
func _give_hacking(unit: Unit, level: int) -> void:
	var instance: SkillInstance = null
	for s in unit.get_skills():
		if s.skill_data == HACKING:
			instance = s
	if instance == null:
		instance = SkillInstance.new()
		instance.skill_data = HACKING
		# add_skill reparents, so the instance needs a parent first.
		add_child(instance)
		unit.add_skill(instance)
	instance.levels_purchased = 1
	while TerminalHack.skill_of(unit) < level and instance.levels_purchased < 40:
		instance.levels_purchased += 1


func _sit(terminal: Terminal) -> void:
	terminal.use(PartyManager.leader)
	await _wait(0.6)
	_check("at the terminal", Terminal.active == terminal)


## A live wrong word, preferring one that shares letters with the
## password (the guess that tells you something).
func _alive_dud(run: TerminalHackRun, alike: bool) -> int:
	var best := -1
	for n in run.words.size():
		var w: Dictionary = run.words[n]
		if not w.alive or w.tried or w.word == run.password:
			continue
		if best < 0 or (alike and TerminalHackRun.likeness(w.word, run.password) > TerminalHackRun.likeness(run.words[best].word, run.password)):
			best = n
	return best


func _password_index(run: TerminalHackRun) -> int:
	for n in run.words.size():
		if run.words[n].word == run.password:
			return n
	return -1


func _alive_count(run: TerminalHackRun) -> int:
	return run.words.filter(func(w: Dictionary) -> bool: return w.alive).size()


## The first cell that opens a usable bracket pair, or -1.
func _pair(run: TerminalHackRun) -> int:
	for i in TerminalHackRun.CELLS:
		if run.pair_end(i) >= 0 and run.word_at(i) < 0:
			return i
	return -1


func _guess_wrong(run: TerminalHackRun) -> void:
	var dud := _alive_dud(run, false)
	await _walk_to(run, run.words[dud].start, 0.06)
	await _wait(0.25)
	await _key(KEY_ENTER, 0.6)


## Real arrow presses, rows first, until the cursor's span covers target.
func _walk_to(run: TerminalHackRun, target: int, delay := 0.1) -> void:
	_page = Terminal.active.get_node("ScreenViewport/TerminalScreen")
	for _n in 80:
		var grid := _page.hack_grid()
		if grid == null:
			return
		var span := run.span_at(grid.cursor)
		if target >= span.x and target < span.y:
			return
		var a := TerminalHackGrid.cell_place(grid.cursor)
		var b := TerminalHackGrid.cell_place(target)
		var key := KEY_DOWN if b.x > a.x else KEY_UP if b.x < a.x else KEY_RIGHT if b.y > a.y else KEY_LEFT
		await _key(key, delay)
	print("walk_to %d gave up at %d" % [target, _page.hack_grid().cursor])


func _press_and_settle_escape() -> void:
	_press_escape()
	await _wait(1.2)
