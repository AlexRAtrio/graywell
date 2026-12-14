class_name PawnAtlas
## Builds the alien sprite atlas in code, in the same flat style as the map:
## seen from above-front, one dark outline round the whole figure and a soft
## shadow. 6 columns (walk 0-3, panic 4-5) by 5 rows, CELL_W x CELL_H pixels:
##   drone     the swarm: a hunched grey-green bug with a bulb head, big black eyes and feelers
##   crusher   huge, purple, armoured, with two claws; breaks walls
##   spitter   thin, with a long neck and a glowing acid sac; shoots buildings
##   overseer  tall, a magenta crest; steadies the swarm around it
##   bloater   swollen orange belly that glows; bursts against walls
##   overlord  (drawn three times bigger) crimson, a crown of horns, claws and red eyes

const CELL_W := 14
const CELL_H := 16
const OUTLINE := Color("#1d1a17")
const SHADOW := Color(0, 0, 0, 0.25)
const EYE := Color("#101418")
const ROWS := 6
const OVERLORD_ROW := 5

# Per type: carapace, belly/trim, body half-size, head half-size, accent.
const TYPES := [
	{"body": Color("#7f8f6a"), "trim": Color("#5f6e4c"), "bs": Vector2(3.4, 2.8), "hs": Vector2(3.0, 3.4), "accent": Color("#b8c98f")},
	{"body": Color("#6c4a86"), "trim": Color("#4a3160"), "bs": Vector2(4.3, 3.6), "hs": Vector2(2.6, 2.4), "accent": Color("#a07cc0")},
	{"body": Color("#6f7d58"), "trim": Color("#4f5a3c"), "bs": Vector2(2.8, 2.6), "hs": Vector2(2.4, 2.6), "accent": Color("#d8e03a")},
	{"body": Color("#4d5560"), "trim": Color("#363c45"), "bs": Vector2(3.6, 3.0), "hs": Vector2(2.8, 3.6), "accent": Color("#e0409a")},
	{"body": Color("#8a6a4a"), "trim": Color("#6a4e34"), "bs": Vector2(4.2, 3.6), "hs": Vector2(2.4, 2.4), "accent": Color("#ff9a2a")},
	{"body": Color("#8e2a2a"), "trim": Color("#5a1818"), "bs": Vector2(4.6, 3.4), "hs": Vector2(3.0, 2.6), "accent": Color("#e8c25a")},
]


static func build() -> ImageTexture:
	var img := Image.create(CELL_W * 6, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for row: int in range(ROWS):
		for col: int in range(6):
			var cell := _alien(row, TYPES[row], col)
			img.blit_rect(cell, Rect2i(0, 0, CELL_W, CELL_H), Vector2i(col * CELL_W, row * CELL_H))
	return ImageTexture.create_from_image(img)


static func _alien(kind: int, t: Dictionary, frame: int) -> Image:
	var img := Image.create(CELL_W, CELL_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var panic := frame >= 4
	var bob := 0.0 if frame % 2 == 0 else -1.0
	var step: float = 0.0 if panic else [0.0, 1.0, 0.0, -1.0][frame]
	var bs: Vector2 = t["bs"]
	var hs: Vector2 = t["hs"]
	var body: Color = t["body"]
	var trim: Color = t["trim"]
	var accent: Color = t["accent"]
	if panic:
		body = body.lerp(Color.WHITE, 0.3)
	var cx := CELL_W / 2.0
	var body_c := Vector2(cx, CELL_H - 3.2 - bs.y + bob)
	var neck := 2.4 if kind == 2 else 0.0
	var head_c := Vector2(cx, body_c.y - bs.y - hs.y + 2.2 - neck)
	# Legs: three short pairs, alternating with the walk; flailing in panic.
	for k: int in range(3):
		var lx := body_c.x - bs.x + 0.6 + k * (bs.x - 0.6)
		var off := step if k % 2 == 0 else -step
		if panic:
			off = 1.5 if (k + frame) % 2 == 0 else -1.5
		_disc(img, Vector2(lx + off * 0.5, CELL_H - 2.6), Vector2(0.8, 1.2), trim.darkened(0.2))
	if kind == 1 or kind == 5:
		# Crusher and overlord claws, held out front.
		for sgn: float in [-1.0, 1.0]:
			_disc(img, Vector2(cx + sgn * (bs.x + 0.6), body_c.y - 1.0 + (0.0 if not panic else -2.0)), Vector2(1.7, 1.5), accent)
	if kind == 2:
		_disc(img, Vector2(cx, body_c.y - bs.y), Vector2(0.9, neck + 1.0), body)   # the neck
	_disc(img, body_c, bs, body)
	# Carapace plates: a darker band across the back.
	for x: int in range(CELL_W):
		var y := int(body_c.y - 0.5)
		if img.get_pixel(x, y).a > 0.0 and absf(x + 0.5 - body_c.x) < bs.x - 0.5:
			img.set_pixel(x, y, trim)
	match kind:
		2:   # acid sac on the back
			_disc(img, body_c + Vector2(0, 0.6), Vector2(1.6, 1.4), accent)
		4:   # glowing belly
			_disc(img, body_c + Vector2(0, 0.8), Vector2(bs.x - 1.2, bs.y - 1.2), accent)
			_disc(img, body_c + Vector2(-0.8, 0.2), Vector2(0.8, 0.7), accent.lightened(0.5))
	_disc(img, head_c, hs, body.lightened(0.08))
	# Feelers (drones, spitters) or a crest (overseers).
	if kind == 0 or kind == 2:
		var droop := 1.5 if panic else 0.0
		for sgn: float in [-1.0, 1.0]:
			var a := head_c + Vector2(sgn * 1.0, -hs.y + 0.5)
			for k: int in range(3):
				var q := a + Vector2(sgn * (k + 1) * 0.8, -(k + 1) * 0.9 + droop * k * 0.5)
				if q.x >= 0 and q.y >= 0 and q.x < CELL_W and q.y < CELL_H:
					img.set_pixelv(Vector2i(q), trim.darkened(0.3))
	elif kind == 5:
		# A crown of three horns.
		for hx: float in [-2.0, 0.0, 2.0]:
			var tall := 3 if hx == 0.0 else 2
			for k: int in range(tall):
				var q := head_c + Vector2(hx, -hs.y - k + 0.5)
				if q.y >= 0 and q.x >= 0 and q.x < CELL_W:
					img.set_pixel(int(q.x), int(q.y), accent if k < tall - 1 else accent.lightened(0.4))
	elif kind == 3:
		for k: int in range(4):
			var q := head_c + Vector2(0, -hs.y - k + 0.5)
			if q.y >= 0:
				img.set_pixel(int(q.x), int(q.y), accent)
				if k < 3:
					img.set_pixel(int(q.x) - 1, int(q.y) + 1, accent.darkened(0.2))
					img.set_pixel(int(q.x) + 1, int(q.y) + 1, accent.darkened(0.2))
	# Big black eyes, wide apart; wider and with a gaping mouth in panic.
	var ey := int(head_c.y + 0.2)
	var ex := int(head_c.x)
	var spread := 2 if hs.x >= 2.8 else 1
	for sgn: int in [-1, 1]:
		var x0 := ex + (sgn * spread) - (1 if sgn < 0 else 0)
		for q: Vector2i in [Vector2i(x0, ey), Vector2i(x0, ey - 1), Vector2i(x0 + sgn, ey), Vector2i(x0 + sgn, ey - 1)]:
			if q.x >= 0 and q.x < CELL_W:
				img.set_pixelv(q, EYE)
		if not panic:
			img.set_pixel(x0, ey - 1, Color("#ff5040") if kind == 5 else Color("#cfe8ff"))   # a glint; the overlord's glow red
	if panic:
		img.set_pixel(ex - 1, ey + 2, EYE)
		img.set_pixel(ex, ey + 2, EYE)
	_outline(img)
	var shadow := Image.create(CELL_W, CELL_H, false, Image.FORMAT_RGBA8)
	shadow.fill(Color(0, 0, 0, 0))
	_disc(shadow, Vector2(cx, CELL_H - 2.0), Vector2(bs.x + 1.0, 1.4), SHADOW)
	shadow.blend_rect(img, Rect2i(0, 0, CELL_W, CELL_H), Vector2i.ZERO)
	return shadow


static func _disc(img: Image, c: Vector2, r: Vector2, color: Color) -> void:
	for y: int in range(CELL_H):
		for x: int in range(CELL_W):
			var d := Vector2((x + 0.5 - c.x) / r.x, (y + 0.5 - c.y) / r.y)
			if d.length_squared() <= 1.0:
				img.set_pixel(x, y, color)


## One pixel of outline round everything opaque.
static func _outline(img: Image) -> void:
	var src := img.duplicate() as Image
	for y: int in range(CELL_H):
		for x: int in range(CELL_W):
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < CELL_W and q.y < CELL_H and src.get_pixel(q.x, q.y).a > 0.0:
					img.set_pixel(x, y, OUTLINE)
					break
