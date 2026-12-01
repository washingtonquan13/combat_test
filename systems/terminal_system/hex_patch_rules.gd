class_name HexPatchRules
extends PcHackRules
## HEX_PATCH.EXE, the high-security bypass for a PersonalComputer, and how
## hard it is (see HexPatch). The
## trace is in percent: it rises with every action, and at 100 the
## terminal locks.

## Bytes in the target sequence. With INJECT charges it starts 90 90.
@export_range(2, 8) var sequence_length: int = 4
@export_range(0, 4) var inject_charges: int = 2
## Trace added by a SWAP.
@export var trace_per_move: float = 5.0
@export var trace_per_inject: float = 8.0
@export var trace_per_peek: float = 10.0
## Trace added by an EXECUTE that finds no match.
@export var trace_per_miss: float = 20.0
## The trace rises on its own instead of per action (a missed EXECUTE
## still adds its share).
@export var realtime_trace: bool = false
@export var trace_per_second: float = 1.2
## Read-only bytes scattered through the dump; they can't be swapped or
## written.
@export_range(0, 60) var locked_byte_count: int = 10
## How long PEEK lights its row.
@export var peek_seconds: float = 2.0


func make_window(_password: String) -> RetroToolWindow:
	return HexPatch.new()
