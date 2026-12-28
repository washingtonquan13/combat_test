class_name HairStyle
extends Resource
## A hairstyle anybody can wear (Character.hair). The unit system owns it
## (docs/systems/unit.md). It holds the hairs; the colour is the wearer's own
## (hair_head.gd), and how it sits on each head is a small file of the pair
## (hair_fit.gd).
##
## Files are named by path, so a style loads without its hairs (tens of
## megabytes) and still loads where they are missing.

@export var display_name: String = ""
## A folder of tools/body_lab/hair/bake_hair.gd: cut.res, and on_WHO.res for
## each head it has been fitted to. Empty is a shaved head.
@export_dir var folder: String = ""
## For the button in character creation.
@export_file("*.res") var picture: String = ""


func is_shaved() -> bool:
	return folder == ""


func cut_path() -> String:
	return folder.path_join("cut.res")


func fit_path(who: String) -> String:
	return folder.path_join("on_%s.res" % who)


func fits(who: String) -> bool:
	return is_shaved() or (ResourceLoader.exists(cut_path()) and ResourceLoader.exists(fit_path(who)))
