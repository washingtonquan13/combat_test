# Credits

## Ability icons

From [game-icons.net](https://game-icons.net), licensed under
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Rasterised to
128 px PNG (white on black) in `assets/ability_icon/`.

| File | Icon | Author |
|---|---|---|
| magic_missile_icon.png | Energy arrow | Lorc |
| fog_cloud_icon.png | Fog | Delapouite |
| darkness_icon.png | Eclipse | Lorc |
| enlarge_icon.png | Expand | Delapouite |
| reduce_icon.png | Contract | Delapouite |
| fly_icon.png | Angel wings | Lorc |
| fire_breath_icon.png | Fire breath | Lorc |
| wall_of_fire_icon.png | Firewall | Delapouite |
| web_icon.png | Spider web | Lorc |
| create_water_icon.png | Water splash | Lorc |
| pick_up_icon.png | Grab | Lorc |
| attack_icon_melee.png | Broadsword | Lorc |
| fireball_icon.png | Fireball | Lorc |
| attack_icon_ranged.png | High shot | Lorc |
| reload_icon.png | Reload gun barrel | Delapouite |
| bless_icon.png | Spiked halo | Lorc |
| cure_icon.png | Remedy | Delapouite |
| heal_icon.png | Heart plus | Zeromancer |
| deceptive_attack_icon.png | Sly | Lorc |
| grease_icon.png | Oily spiral | Lorc |
| jump_icon.png | Jump across | Delapouite |
| knockback_icon.png | Push | Delapouite |
| shield_icon.png | Magic shield | Lorc |
| sleep_spell_icon.png | Night sleep | Delapouite |
| summon_icon.png | Pentagram rose | Lorc |
| target_head_icon.png | Headshot | Lorc |
| target_vitals_icon.png | Pierced heart | Lorc |
| weaken_icon.png | Broken skull | Lorc |
| fire_bolt_icon.png | Fire ray | Lorc |
| ray_of_frost_icon.png | Ice bolt | Lorc |
| lightning_bolt_icon.png | Focused lightning | Lorc |
| shadow_step_icon.png | Shadow follower | Lorc |
| puddle_step_icon.png | Droplet splash | Lorc |
| wall_of_water_icon.png | Big wave | Lorc |
| hide_icon.png | Hood | Lorc |

## Night sky stars

Star positions, brightness and colours in `assets/sky/stars/star_catalogue.tres`
come from [d3-celestial](https://github.com/ofrohn/d3-celestial) by Olaf Frohn,
BSD 3-Clause (`assets/sky/stars/LICENSE.txt`), built on the XHIP / Hipparcos
catalogue (Anderson & Francis 2012, VizieR V/137D). The faintest stars and the
Milky Way picture are our own.

## Skin and eye shaders

- `addons/human_shaders/`: [HumanShaders](https://github.com/matmadness/HumanShaders)
  by MatMADNESS, MIT (`addons/human_shaders/LICENSE`; its README also names CC BY 4.0),
  built on RustyRoboticsBV's GodotStandardLightShader. Trimmed to what we use; the skin
  shader's detail fade distance is changed.
- Eyes: [Advanced Eye Shader for Godot](https://brobpy.itch.io/eye) by brobpy, a paid
  pack. Its files and our shader built from it are not in this repository, because its
  licence does not allow redistribution (`addons/brobpy/` is ignored).
- Teeth, gums and tongue: `tools/body_lab/godot/mouth.gdshader` translates the Blender mouth
  material of [CharMorph Vitruvian](https://github.com/Upliner/CharMorph-Vitruvian) by Sean Buckley
  and Olaf Delgado-Friedrichs, CC0. Its three pictures are not in this repository.
