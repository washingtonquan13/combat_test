# Combat animation: design bible

What a weapon attack has to look and feel like, and the numbers that get it there. The first two attacks made this way are `Attack/Slash` and `Attack/Thrust` in `assets/attack_animations.tres`. How the game plays them is in [abilities.md](../systems/abilities.md) ("Moments come from the clip").

## The idea

**Contrast sells the hit, not speed.** A slow, tense coil makes a fast strike look fast. Speeding everything up removes the coil and reads as a film on fast forward.

**The body carries the weight.** Deep stance, hips first, shoulders after, arm and blade last, then a settle. We do not use hitstop, freeze frames or camera shake to fake it.

## The six beats

| Beat | What happens | How time runs | Slash | Thrust |
|---|---|---|---|---|
| 1. Load | From the stance to the coil by the shortest path, no flourish | Normal | 0.00-0.50 s | 0.00-0.46 s |
| 2. Coil | Lowest and most twisted, eyes on the target. Never frozen: he keeps sinking | Creeps | 0.50-0.95 | 0.46-0.90 |
| 3. Launch | Hips turn in, chest and arm still behind them | Gathers speed | 0.95-1.17 | 0.90-1.05 |
| 4. Strike | The blade crosses the target | Whips, about 0.1 s | hit 1.22 | hit 1.10 |
| 5. Past and hold | Body and blade go a little too far, ease back, hold the pose | Stops hard, then almost still | to 1.8 | to 1.6 |
| 6. Recover | Back to the exact stance he started in | Normal | to 2.65 | to 2.40 |

The hit comes a little before half way. If a clip is too long, shorten the recovery or cut a movement out of the wind-up. Do not play the whole thing faster.

## Timing: one curve

The poses stay as performed. A curve says which moment of the performance shows at each moment of the game: nearly flat in the coil, steep through the strike, nearly flat in the hold.

- Load and recovery: no more than about one and a half times the speed they were performed at. The first slash ran its wind-up at about twice that and was rejected: "There's no anticipation and it seems sped up".
- Strike: the hand peaks at 20 to 35 metres a second (slash 32, thrust 23; the basic swing we measured in Baldur's Gate 3 is about 35).

## Poses: push the extremes

On a layer of its own in Blender, with keys only at the extreme poses and curves between them. The performance underneath stays untouched, so every push can be turned up, down or off.

| Extreme | Push |
|---|---|
| Deepest coil | Hips 7 cm lower and 7 cm back. Hips, spine and chest each 5 to 9 degrees further round. The head turns back by as much, so the eyes stay on the target |
| Launch | Hips already past the middle, chest still turned away, blade trailing |
| Hit | Almost no push: this pose has to land exactly |
| Past the end | 5 to 8 cm deeper and further forward, chest and blade a few degrees too far |
| Settled | About half of that |

Keep it moderate. Bigger than this starts to look like a cartoon.

## Space

- One attack per clip, about one step, no spins and no leaps past the target.
- Bodies are 25 cm in radius and a sword reaches 1 m between them, so fighters stand at most **1.5 m** apart, centre to centre. Judge every attack at that distance with somebody standing there, not alone on an empty floor.
- At the hit the blade is dead ahead and reaches 1.5 to 2 m. The hips travel no more than about 70 cm and the front toes land about 1 m out.
- The hit key (`impact`) sits on the frame where the blade crosses the target.

## Clean before you judge

Check these in numbers first, then look from the side **and** from the game camera:

1. **Shake.** A body part that should be still is still. Smooth hard in the coil and the hold, barely at all in the strike.
2. **Feet.** A foot that is down does not move.
3. **Blade.** Never inside the body or the floor.
4. **Wrist.** No more than about 50 degrees of bend; the grip turns in the fist to make up the rest.
5. **Ends.** First and last frame are exactly the weapon's stance.

## New attack, in order

1. A new performance for this attack. Never cut one out of a cutscene.
2. Clean it.
3. Shape the time curve.
4. Push the poses in Blender.
5. Film a real hit at 1.5 m, side and game camera.
6. Into the library with its hit key; the old clip stays, so switching back is one line.

## Known limits

- Closer than about 1.2 m the front leg of both attacks overlaps the target's. The clips do not know how far away the target is.
- The air attacks (`Attack/Slash_Air`, hit 1.32 s; `Attack/Thrust_Air`, hit 1.05 s) are made for a target about level with the flier. `AirLunge` turns the body to point at one below, above or further off and lengthens the lunge to reach them, by the markers "lunge", "reach", "back" and "home". An air attack without all four is not aimed.
