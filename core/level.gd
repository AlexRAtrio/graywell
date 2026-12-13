class_name Level
extends RefCounted
## A hand-made level from a text file: one character per tile, one line per row.
## Lines starting with ';' are comments. The characters set the terrain the
## rules use; the game also reads them to pick what to draw (snow vs road...).
##
##   .  snow        ,  road        ~  ice         (open ground)
##   #  building wall (blocks movement and sight)
##   R  rock        T  dead pine   (block movement and sight)
##   r  rubble / ruins (hard cover)
##   c  crates      s  sandbags    (light cover)
##   B  the beacon  K  where the keeper starts (open ground)

const DEFAULT_PATH := "res://levels/ridge.txt"
const LEGEND := {
	".": TileGrid.Terrain.OPEN, ",": TileGrid.Terrain.OPEN, "~": TileGrid.Terrain.OPEN,
	"K": TileGrid.Terrain.OPEN,
	"#": TileGrid.Terrain.WALL,
	"R": TileGrid.Terrain.ROCK, "T": TileGrid.Terrain.ROCK,
	"r": TileGrid.Terrain.RUINS,
	"c": TileGrid.Terrain.SANDBAGS, "s": TileGrid.Terrain.SANDBAGS,
	"B": TileGrid.Terrain.BEACON,
}

var rows: PackedStringArray = PackedStringArray()
var width: int = 0
var height: int = 0
var beacon: Vector2i = TileGrid.NO_CELL
var keeper_start: Vector2i = TileGrid.NO_CELL
var errors: PackedStringArray = PackedStringArray()


static func load_file(path: String = DEFAULT_PATH) -> Level:
	if not FileAccess.file_exists(path):
		var missing := Level.new()
		missing.errors.append("%s: file not found" % path)
		return missing
	return parse(FileAccess.get_file_as_string(path))


static func parse(text: String) -> Level:
	var level := Level.new()
	for raw: String in text.split("\n"):
		var line := raw.strip_edges(false, true)
		if line.is_empty() or line.begins_with(";"):
			continue
		level.rows.append(line)
	level.height = level.rows.size()
	for row: String in level.rows:
		level.width = maxi(level.width, row.length())
	for y: int in range(level.height):
		var row := level.rows[y]
		if row.length() != level.width:
			level.errors.append("row %d is %d wide, expected %d" % [y, row.length(), level.width])
		for x: int in range(row.length()):
			var ch := row[x]
			if not LEGEND.has(ch):
				level.errors.append("unknown tile '%s' at %d,%d" % [ch, x, y])
			elif ch == "B":
				level.beacon = Vector2i(x, y)
			elif ch == "K":
				level.keeper_start = Vector2i(x, y)
	if level.beacon == TileGrid.NO_CELL:
		level.errors.append("no beacon (B)")
	if level.keeper_start == TileGrid.NO_CELL:
		level.errors.append("no keeper start (K)")
	return level


func is_valid() -> bool:
	return errors.is_empty()


## The level character at a cell ("." off the map or past a short row).
func symbol(cell: Vector2i) -> String:
	if cell.y < 0 or cell.y >= height or cell.x < 0 or cell.x >= rows[cell.y].length():
		return "."
	return rows[cell.y][cell.x]


func build_grid() -> TileGrid:
	var grid := TileGrid.new(width, height)
	for y: int in range(height):
		for x: int in range(width):
			grid.set_terrain(Vector2i(x, y), LEGEND.get(symbol(Vector2i(x, y)), TileGrid.Terrain.OPEN))
	return grid
