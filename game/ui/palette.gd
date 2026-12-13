class_name Palette
extends RefCounted
## Shared colours for the board and the UI.

const BACKGROUND := Color("#0b0f14")
const INK := Color("#efe8d2")
const DIM := Color("#b4ae98")
const ACCENT := Color("#ff7a2f")
const PANEL := Color(0.07, 0.09, 0.07, 0.92)
const PANEL_LINE := Color("#3b4329")

const MOOD_BAND := Color("#86d86f")
const MOOD_SHAKEN := Color("#ff5d4c")
const MOOD_RESTLESS := Color("#71b9ff")
const MOOD_PANIC := Color("#ffd23a")

const KEEPER := Color("#3f74d8")
const RAIDERS := {
	"grunt": Color("#8a9a55"),
	"berserker": Color("#e0553a"),
	"sniper": Color("#a07fd0"),
	"officer": Color("#d9b44a"),
	"scout": Color("#5fc4b8"),
	"engineer": Color("#c98a4b"),
	"grenadier": Color("#b0b0b0"),
}


static func raider(raider_type: String) -> Color:
	return RAIDERS.get(raider_type, Color.GRAY)


static func mood(r: RaiderState) -> Color:
	if r.panicking:
		return MOOD_PANIC
	if r.in_band():
		return MOOD_BAND
	return MOOD_SHAKEN if r.offset() < 0 else MOOD_RESTLESS
