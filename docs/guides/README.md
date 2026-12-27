# Making characters: guides

How our people, clothes and creatures are made, from the first picture to the game file. How the game *uses* them is in [unit.md](../systems/unit.md) ("Vitruvian people").

| Guide | What it covers |
|---|---|
| [Vitruvian body](vitruvian_body.md) | The shared body, and everything we changed on it |
| [Outfits](outfits.md) | From a blank to clothes that move with the body |
| [Harpy](harpy.md) | The first creature: feathers, bird legs, wings, eyes |
| [Combat animation](combat_animation.md) | What an attack must look and feel like: beats, timing, poses, space, checks |
| Heads | `reports/body_lab/heads/README.md` (steps, commands, traps) |
| Hair | `reports/body_lab/cast/hair/ROLLOUT.md`, and a README for each hairstyle |

**What git holds.** The shared rig, the viewing stages and the bakers (`tools/body_lab/`) are in git. The working folder `reports/body_lab/` is not: most scripts named here, their data and the heads and hair guides exist only on the machine they were made on. Finished bodies and outfits (`assets/characters/vitruvian/`, `assets/wearables/padded/`) are not in git either.

## Rules for all of it

1. **One mesh.** Everybody is the same Vitruvian mesh with the same points in the same order. That is what lets skeleton weights, face shapes, clothes and fixes be shared.
2. **Fix the template, not the person.** A fault on one body is nearly always a fault in the shared step. Tune on one man and one woman; the others get an automatic check.
3. **The source is never changed.** Every edit is a layer or a new file.
4. **A generated model is a scan.** Its shape and colour are carried onto our mesh. The generated mesh itself does not go into a body or a garment.
5. **Pictures before models.** The concept picture is approved before a 3D model is generated.
6. **Look after every rebuild**, also at the parts you did not change. Hair and collars have broken that way.

## The whole road for one person

1. Head: scan to stage folder (heads guide).
2. Lips, face shapes, hair, each a pass over the finished head.
3. Body: pick a shape ([Vitruvian body](vitruvian_body.md)).
4. `cast/scripts/one_person.sh ID` in `reports/body_lab/`: joins head and body, puts both on the skeleton, dresses them and bakes the game files. What each person is made of stands in `cast/scripts/people.sh`. Two to three minutes.
5. `tools/body_lab/godot/cast_film.tscn -- --ids=ID --look=DIR`: face, collar, side, back, hands and whole figure in the game's light.
6. Padded outfit, if worn ([Outfits](outfits.md)).
