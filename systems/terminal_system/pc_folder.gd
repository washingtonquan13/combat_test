class_name PcFolder
extends Resource
## A folder on a PersonalComputer: files (PcDocuments, named by their
## title) and folders inside it. The desktop's Files window walks it; the
## Recycling holds one too.

## Shown in the Files window's path and under its icon.
@export var name: String = ""
@export var folders: Array[PcFolder] = []
@export var documents: Array[PcDocument] = []


func is_empty() -> bool:
	return folders.is_empty() and documents.is_empty()


