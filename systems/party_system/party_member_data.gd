class_name PartyMemberData
extends Resource
## A data-only snapshot of one party member — everything about a
## Character that isn't recoverable from a UnitDefinition. The SAVE
## format: Character.to_record()/from_record() (through
## PartyManager.record_of/adopt_record) write and read it; character
## creation and the starting party build one to adopt.
## Travel does not use it — the Character itself is handed between bodies
## (Unit.release_character/adopt_character).
##
## definition is nullable: present for a recruited demon or an authored
## companion (a real species template — see UnitDefinition's own header),
## null for a character-creation leader, who is genuinely individual, not
## an instance of a shared species. Character.from_record() and
## PartyManager.spawn_body() branch on this: which scene to instantiate,
## and whether the definition cascade runs at all.
##
## Deliberately NOT recorded: active status effects (every status in this
## project is turn-duration combat state, and world travel only ever
## happens out of combat — see WorldManager.can_travel()) and world
## position (a saved position from a different level is meaningless, and
## could spawn the party inside geometry; a loaded world's own named spawn
## point is what actually places the party — see PartyManager.embody).

## Stable identity, carried onto the spawned Unit as its
## persistent_id and back off it in PartyManager.record_of.
##
## Generated ONCE, then saved and never regenerated — a turn order, or
## anything else written down about a unit, is only meaningful if the
## same name finds the same person on the far side of a load. Empty on
## a record built before ids existed; PartyManager stamps one then.
@export var id: StringName = &""

@export var definition: UnitDefinition = null
## Whether this record was PartyManager's leader at capture time — read
## by spawn_party() to re-designate the leader among the freshly spawned
## Units, since the old leader reference doesn't survive the world reload
## that made this snapshot necessary in the first place.
@export var is_leader: bool = false

@export var display_name: String = ""
@export var portrait_texture: Texture2D = null
## The body this one was given in character creation, over their
## definition's (Character.look). Null wears the definition's.
@export var look: CharacterPreset = null
## Beard or stubble, chosen with it; null is shaven.
@export var facial_hair: BeardStyle = null
## The hairstyle, likewise; null is the body's own.
@export var hair: HairStyle = null
## Multiplies the colour of the skin; white is the body's own.
@export var skin_tone: Color = Color.WHITE
## Colours of hair, beard and eyes; null is the body's own.
@export var colours: LookColours = null
@export var faction: StringName = &"player"
## Team colors — authored per-instance on Unit (test_arena.tscn's 4
## starting members each set their own), not derivable from definition
## the way most other cascaded fields are. Missing this was a real,
## silent bug: every world reload restored a member's stats but not its
## color, so a party member's HUD/selection-ring color quietly reverted
## to Unit's own script defaults the moment spawn_member() replaced the
## original hand-placed node.
@export var selected_color: Color = Color(1, 0.85, 0.2, 0.9)
@export var hover_color: Color = Color(1, 1, 1, 0.5)

## Every stat base and pool current, in UnitStats.to_dict() shape —
## captured whole, so a stat added to res://data/stats/ survives a world
## reload without this file listing it.
@export var stats: Dictionary = {}
## Advantage id -> level, in UnitAdvantages.to_dict() shape. Empty on a
## record that was authored rather than captured: the unit keeps what its
## definition gave it.
@export var advantages: Dictionary = {}
## Real-time physical movement speed — distinct from Move (the tactical
## move-budget stat) the same way it's distinct on Unit itself. Missing
## this was a silent bug of the exact same shape selected_color's own doc
## comment already records: every world reload restored a member's stats
## but not their physical speed, so a hand-tuned member (test_arena.tscn
## authors 5.0 on all four starting members, Unit's own script default is
## 4.0) quietly reverted the moment spawn_member() replaced the original
## hand-placed node.
@export var move_speed: float = 4.0


@export var alignment: int = 0
@export var tendency: int = 0

@export var abilities: Array[Ability] = []
@export var custom_slots: Array[Ability] = []
## Character.pinned_items: hotbar pins by item type.
@export var pinned_items: Array[ItemDefinition] = []
## Which weapon set was in hand (Unit.active_weapon_set). Restored
## sheathed either way: drawing is a fight's to decide.
@export var active_weapon_set: int = 0

@export var skills: Array[PartySkillRecord] = []

## EquipSlot.Slot (int) -> ItemInstance — a snapshot copy of what was
## worn, sockets and runes included; Character.from_record() equips a
## fresh copy of each, so the record is never the live item.
@export var equipment: Dictionary = {}


## A portrait of somebody made in character creation is no file of the game's,
## so it carries its own picture into the save.
const PICTURE: StringName = &"picture"


static func picture_of(image: Image) -> ImageTexture:
	image.convert(Image.FORMAT_RGB8)
	var written: PackedByteArray = image.save_webp_to_buffer(true, 0.92)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta(PICTURE, written)
	return texture


## Null when `written` is no picture.
static func picture_from(written: PackedByteArray) -> ImageTexture:
	var image := Image.new()
	return picture_of(image) if not written.is_empty() and image.load_webp_from_buffer(written) == OK else null
