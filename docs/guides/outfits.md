# Outfits: from a blank to clothes in the game

Part of [Making characters](README.md). Paths are from `reports/body_lab/clothes/` unless they start with `tools/`. Run the scripts from the project root with `python -I`.

## The idea
Every garment starts as a **blank**: a plain piece cut from the shared body, with no design in it. A generated 3D garment is a **scan** laid over the blank, which takes on its folds, edges and colour. Because all bodies share one mesh, a blank fits everyone, keeps its flat layout and knows how to move.

Blanks carry **no design detail**: no quilting, soles, laces or buckles. Those come from the scan or are pieces of their own.

## Steps

| # | Step | Script | Gives |
|---|---|---|---|
| 1 | Cut the blanks from a body | `scripts/templates.py BODY.npz OUT.npz` | plain pieces |
| 2 | Sewing lines, smoothed | `scripts/seams.py`, `settle.py` | where the cloth is cut |
| 3 | Lay the pieces flat | `scripts/unwrap.py` (Blender), `pack.py` | one layout for all bodies |
| 4 | Guide picture of one blank | `scripts/guide.py` | the outline a concept must keep |
| 5 | Concept picture, then the 3D model | Tripo | the scan |
| 6 | Unpack the scan | `../heads/scripts/unpack.py` | surface and colour |
| 7 | Mould the blank on the scan | `mould.py` (shirt), `mould2.py` (jeans), `mould_boot.py` (boots) | detail that fits every body |
| 8 | Dress one body shape | `dress.py`, `dress2.py`, `dress_over.py` | the finished garment |
| 9 | Put it on the skeleton | `wear.py`; for the cast `cast/scripts/wear_man.py`, `cast/scripts_women/wear_woman.py` | clothes that bend with the skin beneath |
| 10 | Check the seams | `scripts/check_seams.py ID...` | overlaps and hidden skin |
| 11 | Bake | `tools/body_lab/godot/bake_person.gd`, `bake_outfit.gd` | game files |

`scripts/make.sh` runs steps 1 to 3 on three bodies. `../bodyshape/trial.sh` cuts the everyday clothes to a new body shape.

### Pictures and scans (steps 4 to 6)
- Open the reference pictures before writing the prompt.
- Give the picture generator **one blank alone on plain grey** and ask it to trace the outline. A crop of the whole figure drifted badly.
- Never describe a chosen concept again in words. Edit the chosen picture.
- One garment per model. Do not split a piece that the concept shows whole.
- Generate garments **without straps, belts and buckles**. Those get their own picture and mesh.
- Every generation costs credits: agree on the price first.

### Dressing (steps 8 and 9)
- Each point of a garment takes its bones and joint corrections from the skin beneath, evened out over the cloth.
- Stiff things (belt with buckle, straps) move as one piece or share one mix of bones with the cloth under them. Layers that move alike do not come through each other.
- What is worn over a loose shirt presses it flat. Build the upper layer over the pressed shirt, or everything ends up bulky.

## The seam contract
`seams.json` holds the numbers, `SEAMS.md` explains them. In short:

1. Garments begin and end on the same loops of the body, on every body.
2. The shirt runs at least 5 cm over the trousers, the boots at least 5 cm over the trouser legs.
3. The under layer gives way, never the upper one.
4. A garment hides only skin at least 22 mm inside its own edge, and cloth 30 mm inside.
5. Plain covers return over chest and hips whenever shirt or trousers come off.

This is a rule for making clothes. The game does not know it; it only shows and hides parts prepared here.

## The padded outfit
Quilted coat, sleeves, vambraces, wool trousers, belt, chest straps, long gauntlets, medieval boots.

- **Sleeves follow the arm.** Only the part inside the padding hangs from the armhole's edge; from 6 to 40 mm outside it the sleeve goes over to the arm's own bones (`LEAVES` in `padded/sleeve_full/scripts/skin_s.py`). Counted in rows, the chest held on 12 cm down the arm and a raised arm sagged at the shoulder.
- **After a body is rebuilt, rebuild its hidden-skin lists** (`hide_split.py`, `wear_c.py`, `hide_s.py`, `wear_s.py`), then bake. They count the body's points: the neckline of 2026-12-25 added some, and the bake then said "Out of bounds get index".
- `bash padded/sleeve_full/scripts/fit_person.sh ID [FROM]` fits everything but the gauntlets on one person from the finished moulds. `FROM` is `blank`, `gambeson`, `split`, `sleeve` or `boots`.
- `bash gauntlet_c/scripts/person.sh ID` fits the gauntlets.
- `bash outfit_type.sh ID ...` does all of it for a new body: takes the soft areas out of the person's files (`rig/soft.py --out`; the fitting cannot read them), fits coat, gauntlets, then sleeves (they are pressed in under the gauntlets, so these come first), and puts the soft areas back.
- `bake_outfit.gd -- --id=w6,w4` writes `assets/wearables/padded/ID/`. The person must be baked first, and the outfit again after the person is rebuilt, since it is cut from the person's own skin and shirt.
- The coat's skirt is moved by [`skirt_swing.gd`](../../systems/unit_system/skirt_swing.gd), which works out from the thighs how far each flap must lift. Spring bones with capsules let the legs through.

- **Soft areas:** the pieces carry the body's soft movement (guide to the body, "Soft areas"). After fitting a piece again, run `rig/soft.py` over it, then bake. `Wearable.give` says how much a piece lets through, 1 thin cloth, 0 a plate; the lowest among what is worn counts. The padded coat has 0.3.

Each part has a README with its measurements and known faults: `padded/`, `padded/gambeson/`, `padded/gambeson_split/`, `padded/sleeve_full/`, `gauntlet_c/`, `boots_medieval/`. `gauntlet/` is the older short glove; its hand is still used. Painted wear on the gambeson was tried and rejected; the plain cloth stays.

## Materials
- Cloth: [`cloth.gdshader`](../../tools/body_lab/godot/cloth.gdshader), with a small repeating weave at true thread size. Which weave, how wide and how fuzzy: `FABRICS` in `bake_person.gd`.
- A value read from the mesh (its colour, a `varying`) is clamped to its real range before use. With MSAA, a pixel on the edge of a thin triangle is shaded beyond the triangle, where that value can be far out of range: the trousers flashed white and blue single pixels this way (up to 1000 times too bright, mended 2026-12-28 in [`fabric.gdshaderinc`](../../tools/body_lab/godot/fabric.gdshaderinc)), and Emberlight and glow spread them.
- Darkened folds suit jeans and boots. On the pale shirt they read as dirt.

## Checking
- Tune on one man and one woman. The others get one automatic check for skin coming through; look only at those it flags.
- Look at idle, walk, run, crouch, a swing and a thrust. Crouch and thrust find most faults.
- Test: `test_a_worn_outfit_shows_on_the_body`.

## Open
- The everyday shirt is still lifted over the finished jeans.
- Gloves, jacket and skirt have blanks but no slot in the contract yet.
