class_name ReadablePage
extends Resource
## One printed page of a book (ReadableDefinition.pages). How it is laid
## out (margins, running heads, folios, the drop cap) is the reader's
## (ReadableStage); this is only what is printed on it.

## Set on the page that opens a chapter: its numeral ("I", "II"). That
## page sinks a third down under a chapter head, and its first paragraph
## gets a drop cap. Empty on every other page.
@export var chapter: String = ""
## The running head: the title of the chapter this page belongs to. On a
## chapter's opening page it is the chapter's title.
@export var head: String = ""
## The page's text, BBCode. Paragraphs are split on blank lines; each is
## justified and indented.
@export_multiline var body: String = ""
## The first paragraph runs on from the page before, so it is not
## indented.
@export var cont: bool = false
