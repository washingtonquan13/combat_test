class_name PasswordCrackRules
extends PcHackRules
## PASSCRACK.EXE, the everyday bypass for a PersonalComputer (see
## PasswordCrack), and how hard it is. The pool holds the password's own
## letters and `decoys` more that aren't in it; every wrong try spends one
## of `attempts`, and when they run out the account locks.

## Letters in the pool that are not in the password.
@export_range(0, 12) var decoys: int = 3
## Tries before the account locks.
@export_range(1, 10) var attempts: int = 6


func make_window(password: String) -> RetroToolWindow:
	var window := PasswordCrack.new()
	window.password = password
	return window
