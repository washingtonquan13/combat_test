class_name PcDocument
extends Resource
## One thing to read on a PersonalComputer's desktop: a mail message or a
## personal log entry. The desktop's apps list these and show the body.

## The list line: a mail's subject, a log entry's heading.
@export var title: String = ""
## Who sent it (mail); empty for a log entry.
@export var sender: String = ""
## Shown as written ("11/28", "Tuesday"); nothing is worked out from it.
@export var date: String = ""
@export_multiline var body: String = ""
