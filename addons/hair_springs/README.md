# Hair springs

`HairSprings`, a SkeletonModifier3D that swings the locks of our hair. It moves them by the rules of Godot 4.4's SpringBoneSimulator3D and ends in the same places, but works out where the body's capsules are once a step instead of once for every joint and capsule. It also puts the wind on the locks (`blow`) and writes the bones for the hair's shader (`rows`).

Used by `systems/unit_system/hair_body.gd`, see `docs/systems/wind.md`. Source in `src`; `src/build.bat` builds it with a built godot-cpp 4.4 (set `GODOT_CPP`). godot-cpp, MIT.
