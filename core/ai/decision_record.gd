class_name DecisionRecord
extends RefCounted
## Everything one raider weighed in one decision: the inspector shows it and the
## tests assert on it.
##
## Each candidate is a Dictionary:
##   kind      "move", "hold", "shoot" or "reload"
##   cell      where the raider ends up (Vector2i)
##   delta     projected stance change for a turn spent this way
##   s_after   clamp(stance_base + delta)
##   off       |s_after - T|
##   utility   tactical value (higher is better), jitter included
##   label     short text for the inspector
##   hit_chance  for "shoot" only

var tick: int = 0
var stance_before: float = 0.0
## Stance events since the previous decision: [{"label", "delta"}].
var events: Array[Dictionary] = []
## Per-turn modifiers in force: [{"label", "delta"}].
var modifiers: Array[Dictionary] = []
## stance_before plus one turn of modifiers, the base every candidate builds on.
var stance_base: float = 0.0
var target: float = 0.0
var epsilon: float = 0.0
var panicking: bool = false
var candidates: Array[Dictionary] = []
var pick: Dictionary = {}
var in_band: bool = false
var reason: String = ""


## Candidates ordered for display: closest to T first, then most useful.
func sorted_candidates() -> Array[Dictionary]:
	var list := candidates.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a["off"], b["off"]):
			return a["off"] < b["off"]
		return a["utility"] > b["utility"])
	return list


## "band", "scared" or "comfortable" for a candidate.
func classify(candidate: Dictionary) -> String:
	if candidate["off"] <= epsilon + 1e-6:
		return "band"
	return "scared" if candidate["s_after"] < target else "comfortable"
