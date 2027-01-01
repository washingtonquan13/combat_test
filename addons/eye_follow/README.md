# Eye follow

`EyeFollow` works out where the face round one eye is from the weights of its blend shapes, and refits the tree of boxes that the eye's mirror looks the face up in. `systems/unit_system/eye/eye_follow.gd` does the same in script, number for number, and is used where this is not installed.

Used by `systems/unit_system/eye/worn_eyes.gd`, see `docs/systems/unit.md`. Source in `src`; `src/build.bat` builds it with a built godot-cpp 4.4 (set `GODOT_CPP`). godot-cpp, MIT.
