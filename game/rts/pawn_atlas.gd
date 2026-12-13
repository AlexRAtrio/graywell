class_name PawnAtlas
## Builds the raider sprite atlas in code: colony-sim style pawns seen from
## above-front, a big round head over a rounded body, one dark outline round
## the whole figure and a soft shadow, no legs. 6 columns (walk 0-3, panic
## 4-5) by 5 rows (grunt, brute, sniper, officer, sapper), CELL_W x CELL_H pixels each.

const CELL_W := 14
const CELL_H := 16
const OUTLINE := Color("#1d1a17")
const SHADOW := Color(0, 0, 0, 0.25)

# Per type: body colour, trim, body half-size, skin, hat (transparent for none).
const TYPES := [
	{"body": Color("#8a7756"), "trim": Color("#6b5b40"), "bs": Vector2(3.6, 3.0), "skin": Color("#e2b08a"), "hat": Color(0, 0, 0, 0)},
	{"body": Color("#9a4033"), "trim": Color("#6f2b22"), "bs": Vector2(4.8, 3.6), "skin": Color("#c99271"), "hat": Color(0, 0, 0, 0)},
	{"body": Color("#5d7044"), "trim": Color("#45532f"), "bs": Vector2(3.4, 3.0), "skin": Color("#e6bb96"), "hat": Color("#45532f")},
	{"body": Color("#3a3d45"), "trim": Color("#c0402f"), "bs": Vector2(3.9, 3.2), "skin": Color("#d8a47e"), "hat": Color("#25272d")},
	# Sapper: orange vest with a dark stripe, carries a charge.
	{"body": Color("#d0782c"), "trim": Color("#2b2b2b"), "bs": Vector2(3.7, 3.1), "skin": Color("#dcab86"), "hat": Color("#7a7f86")},
]
const ROWS := 5


static func build() -> ImageTexture:
	var img := Image.create(CELL_W * 6, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for row: int in range(ROWS):
		for col: int in range(6):
			var cell := _pawn(TYPES[row], col)
			img.blit_rect(cell, Rect2i(0, 0, CELL_W, CELL_H), Vector2i(col * CELL_W, row * CELL_H))
	return ImageTexture.create_from_image(img)


static func _pawn(t: Dictionary, frame: int) -> Image:
	var img := Image.create(CELL_W, CELL_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var panic := frame >= 4
	var bob := 0.0 if frame % 2 == 0 else -1.0
	var sway: float = 0.0 if panic else [0.0, 0.6, 0.0, -0.6][frame]
	var bs: Vector2 = t["bs"]
	var body: Color = t["body"]
	var skin: Color = t["skin"]
	if panic:
		body = body.lerp(Color.WHITE, 0.3)
	var cx := CELL_W / 2.0
	var body_c := Vector2(cx + sway, CELL_H - 3.0 - bs.y + bob)
	var head_r := 3.4
	var head_c := Vector2(cx + sway * 0.4, body_c.y - bs.y - head_r + 1.6)
	# Figure, back to front: hands, body, trim, head, hat.
	var hands: Array[Vector2] = []
	if panic:
		var up := 1.0 if frame == 4 else 0.0
		hands = [Vector2(cx - head_r - 1.6, head_c.y - 1.0 - up), Vector2(cx + head_r + 1.6, head_c.y - 1.0 - up)]
	else:
		hands = [Vector2(body_c.x - bs.x - 0.4, body_c.y + 0.6 + sway), Vector2(body_c.x + bs.x + 0.4, body_c.y + 0.6 - sway)]
	for h: Vector2 in hands:
		_disc(img, h, Vector2(1.3, 1.3), skin)
	_disc(img, body_c, bs, body)
	for x: int in range(CELL_W):
		var y := int(body_c.y + bs.y - 1.5)
		if img.get_pixel(x, y).a > 0.0 and absf(x + 0.5 - body_c.x) < bs.x:
			img.set_pixel(x, y, t["trim"])
	_disc(img, head_c, Vector2(head_r, head_r), skin)
	var hat: Color = t["hat"]
	if hat.a > 0.0:
		for y: int in range(CELL_H):
			for x: int in range(CELL_W):
				var d := Vector2(x + 0.5, y + 0.5) - head_c
				if d.length() <= head_r and d.y < -0.6:
					img.set_pixel(x, y, hat)
	# A dark line where the head meets the body, so the two read apart.
	for x: int in range(CELL_W):
		var d := Vector2(x + 0.5, 0) - Vector2(head_c.x, 0)
		var y := int(head_c.y + sqrt(maxf(0.0, head_r * head_r - d.x * d.x)))
		if absf(d.x) < head_r - 0.8 and y < CELL_H and img.get_pixel(x, y + 1).a > 0.0:
			img.set_pixel(x, y, skin.darkened(0.35))
	# Eyes.
	var ey := int(head_c.y + 0.6)
	var ex := int(head_c.x)
	img.set_pixel(ex - 2, ey, OUTLINE)
	img.set_pixel(ex + 1, ey, OUTLINE)
	if panic:
		img.set_pixel(ex - 1, ey + 2, OUTLINE)
		img.set_pixel(ex, ey + 2, OUTLINE)
	_outline(img)
	# Shadow under the feet, behind everything.
	var shadow := Image.create(CELL_W, CELL_H, false, Image.FORMAT_RGBA8)
	shadow.fill(Color(0, 0, 0, 0))
	_disc(shadow, Vector2(cx, CELL_H - 2.0), Vector2(bs.x + 0.8, 1.4), SHADOW)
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
