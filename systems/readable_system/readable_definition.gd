class_name ReadableDefinition
extends Resource
## Something that can be read: a bound book or a loose handwritten note.
## Authored under data/readables/ and hung on an item through
## ItemDefinition.readable, which gives that item a Read in the bag's
## right-click menu and, lying on the ground, in the world's. Reading is
## free and spends nothing (ReadableView).
##
## Only the words live here. How they look (the book's leather, page curl
## and printed layout, the note's paper and hand) is ReadableStage's.

## "book": pages turned one spread at a time, printed in a serif.
## "note": one loose handwritten sheet, nothing to turn.
@export_enum("book", "note") var format: String = "book"
## The book's title, printed as the running head of every left-hand page.
## Shown above the page in the reader for either format.
@export var title: String = ""
## A book's pages, in print order: page 1 is the first right-hand page.
@export var pages: Array[ReadablePage] = []
## A note's text, BBCode. [right]...[/right] for a date or a signature.
@export_multiline var text: String = ""
