class_name PcHackRules
extends Resource
## How a locked PersonalComputer is broken into: the kind of rules names
## the tool (PasswordCrackRules, HexPatchRules) and how hard it is.


## The tool's window, set to crack `password` (the PC's own). Each kind of
## rules makes its own.
func make_window(_password: String) -> RetroToolWindow:
	return null
