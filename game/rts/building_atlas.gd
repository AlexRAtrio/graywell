class_name BuildingAtlas
## Building sprites made in code, in the map's flat style: seen from above
## and a little in front, so each has a lit top and a darker front face, one
## dark outline and a soft shadow. One row of 20x20 cells (a building sits on
## a 16x16 tile and overhangs a little); moving parts (barrels, the catapult
## arm, the lamp's glow) are drawn on top by the game.
##   0 gun pit     sandbags round a steel turret ring
##   1 MG bunker   a squat concrete pillbox with a firing slit
##   2 floodlight  a lattice mast with a lamp head
##   3 generator   a green diesel set with an exhaust stack and hazard stripes
##   4 catapult    a timber frame on skids with a winch drum
##   5 beacon      a relay mast on a concrete pad

const CELL := 20
const COUNT := 6
const OUTLINE := Color("#1d1a17")
const SHADOW := Color(0, 0, 0, 0.28)

enum { GUN, MG, LIGHT, GENERATOR, CATAPULT, BEACON }


static func build() -> ImageTexture:
	var img := Image.create(CELL * COUNT, CELL, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for k: int in range(COUNT):
		var cell := _blank()
		match k:
			GUN:
				_gun_pit(cell)
			MG:
				_bunker(cell)
			LIGHT:
				_floodlight(cell)
			GENERATOR:
				_generator(cell)
			CATAPULT:
				_catapult(cell)
			BEACON:
				_beacon(cell)
		_outline(cell)
		var out := _blank()
		_shadow(out, cell)
		out.blend_rect(cell, Rect2i(0, 0, CELL, CELL), Vector2i.ZERO)
		img.blit_rect(out, Rect2i(0, 0, CELL, CELL), Vector2i(k * CELL, 0))
	return ImageTexture.create_from_image(img)


## The region of building k in the atlas.
static func region(k: int) -> Rect2:
	return Rect2(k * CELL, 0, CELL, CELL)


static func _blank() -> Image:
	var img := Image.create(CELL, CELL, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


# --- Buildings -----------------------------------------------------------------

static func _gun_pit(img: Image) -> void:
	# A ring of sandbags, each bag a little lump with a lit top.
	var c := Vector2(10, 11)
	for k: int in range(14):
		var a := TAU * k / 14.0
		var p := c + Vector2(cos(a) * 7.0, sin(a) * 6.0)
		var bag := Color("#b3a27a") if k % 2 == 0 else Color("#a6956d")
		_disc(img, p + Vector2(0, 1), Vector2(2.4, 1.9), bag.darkened(0.25))
		_disc(img, p, Vector2(2.4, 1.8), bag)
		img.set_pixelv(Vector2i(p + Vector2(-1, -1)), bag.lightened(0.25))
	# The steel ring the gun turns on.
	_disc(img, c, Vector2(4.6, 4.0), Color("#4b5057"))
	_disc(img, c + Vector2(0, -0.5), Vector2(3.6, 3.0), Color("#6c727a"))
	_disc(img, c + Vector2(-1, -1.5), Vector2(1.2, 0.8), Color("#8f969e"))


static func _bunker(img: Image) -> void:
	var top := Color("#9a968c")
	var front := Color("#77736a")
	# Octagon-ish body: front face, then the top.
	_rect(img, 3, 10, 14, 6, front)
	_disc(img, Vector2(10, 9), Vector2(7.5, 5.5), top)
	_disc(img, Vector2(10, 8.5), Vector2(5.5, 3.8), top.lightened(0.08))
	# Firing slit across the front, and pitting in the concrete.
	_rect(img, 5, 12, 10, 2, Color("#1f1d1b"))
	for p: Vector2i in [Vector2i(5, 7), Vector2i(13, 9), Vector2i(8, 5), Vector2i(15, 11), Vector2i(4, 14)]:
		img.set_pixelv(p, front.darkened(0.15))
	# Sandbags heaped on the roof edge.
	for x: int in [4, 8, 12]:
		_disc(img, Vector2(x + 2, 4.5), Vector2(2.2, 1.5), Color("#a6956d"))


static func _floodlight(img: Image) -> void:
	var steel := Color("#5f656c")
	# Tripod feet and a lattice mast.
	for f: Vector2 in [Vector2(4, 18), Vector2(16, 18), Vector2(10, 17)]:
		_line(img, Vector2(10, 9), f, steel.darkened(0.2))
	_rect(img, 9, 6, 3, 11, steel)
	for y: int in range(7, 16, 3):
		img.set_pixel(9, y, steel.lightened(0.2))
		img.set_pixel(11, y + 1, steel.lightened(0.2))
	# Lamp head: a box with a pale lens facing front.
	_rect(img, 5, 2, 11, 5, Color("#3e4348"))
	_rect(img, 6, 3, 9, 3, Color("#d8d2b0"))
	_rect(img, 6, 3, 9, 1, Color("#f2edd0"))


static func _generator(img: Image) -> void:
	var body := Color("#6f7a52")
	_rect(img, 2, 10, 16, 7, body.darkened(0.25))   # front
	_rect(img, 2, 5, 16, 6, body)                     # top
	_rect(img, 2, 5, 16, 1, body.lightened(0.15))
	# Hazard stripes along the base.
	for x: int in range(2, 18):
		img.set_pixel(x, 16, Color("#e0b030") if (x / 2) % 2 == 0 else Color("#2a2620"))
	# Vent grille and a panel with a lit gauge.
	for x: int in range(4, 10, 2):
		_rect(img, x, 11, 1, 4, Color("#3c4430"))
	_rect(img, 12, 11, 4, 3, Color("#d8d8c8"))
	img.set_pixel(13, 12, Color("#d04030"))
	# Exhaust stack.
	_rect(img, 14, 1, 2, 6, Color("#4a4a4a"))
	_rect(img, 13, 1, 4, 1, Color("#2e2e2e"))


static func _catapult(img: Image) -> void:
	var wood := Color("#8a5f35")
	var dark := Color("#6b4626")
	# Two skids and cross beams.
	_rect(img, 3, 4, 3, 14, dark)
	_rect(img, 14, 4, 3, 14, dark)
	_rect(img, 3, 4, 3, 1, wood.lightened(0.15))
	_rect(img, 14, 4, 3, 1, wood.lightened(0.15))
	_rect(img, 3, 7, 14, 2, wood)
	_rect(img, 3, 14, 14, 2, wood)
	# A-frame uprights and the winch drum.
	_line(img, Vector2(5, 15), Vector2(9, 8), wood.lightened(0.1))
	_line(img, Vector2(15, 15), Vector2(11, 8), wood.lightened(0.1))
	_disc(img, Vector2(10, 12), Vector2(2.5, 1.8), Color("#5a5048"))
	img.set_pixel(10, 11, Color("#8f8a82"))


static func _beacon(img: Image) -> void:
	_rect(img, 3, 13, 14, 5, Color("#8a867c"))
	_rect(img, 3, 12, 14, 2, Color("#a4a096"))
	_rect(img, 9, 3, 2, 11, Color("#6b7076"))
	_line(img, Vector2(5, 13), Vector2(9, 5), Color("#5a5f65"))
	_line(img, Vector2(15, 13), Vector2(11, 5), Color("#5a5f65"))
	_rect(img, 7, 1, 6, 3, Color("#3e4348"))
	_rect(img, 8, 2, 4, 1, Color("#ffd23a"))


# --- Drawing helpers ---------------------------------------------------------

static func _rect(img: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h).intersection(Rect2i(0, 0, CELL, CELL)), color)


static func _disc(img: Image, c: Vector2, r: Vector2, color: Color) -> void:
	for y: int in range(CELL):
		for x: int in range(CELL):
			var d := Vector2((x + 0.5 - c.x) / r.x, (y + 0.5 - c.y) / r.y)
			if d.length_squared() <= 1.0:
				img.set_pixel(x, y, color)


static func _line(img: Image, a: Vector2, b: Vector2, color: Color) -> void:
	var steps := ceili(a.distance_to(b) * 2.0)
	for k: int in range(steps + 1):
		var p := Vector2i(a.lerp(b, float(k) / steps).round())
		if p.x >= 0 and p.y >= 0 and p.x < CELL and p.y < CELL:
			img.set_pixelv(p, color)


static func _outline(img: Image) -> void:
	var src := img.duplicate() as Image
	for y: int in range(CELL):
		for x: int in range(CELL):
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < CELL and q.y < CELL and src.get_pixel(q.x, q.y).a > 0.0:
					img.set_pixel(x, y, OUTLINE)
					break


## A soft shadow: the silhouette, shifted down-right.
static func _shadow(out: Image, src: Image) -> void:
	for y: int in range(CELL):
		for x: int in range(CELL):
			if src.get_pixel(x, y).a > 0.0:
				var q := Vector2i(x + 1, y + 2)
				if q.x < CELL and q.y < CELL:
					out.set_pixelv(q, SHADOW)
