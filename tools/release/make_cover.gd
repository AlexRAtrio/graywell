extends SceneTree
## Draws the itch.io cover (docs/itch/cover.png, 630x500) and the logo
## (docs/itch/logo.png, transparent) from the game's own sprites, as pixel
## art at 1/3 scale. Run: godot --headless --path . -s tools/release/make_cover.gd

const W := 210
const H := 167
const AMBER := Color("#ffb63a")
const AMBER_HI := Color("#ffe27a")
const AMBER_LO := Color("#c46a1a")
const INK := Color("#14110f")

# A chunky 7x9 pixel font for the title.
const GLYPHS := {
	"G": [".#####.", "##...##", "##.....", "##.....", "##.####", "##...##", "##...##", "##...##", ".#####."],
	"R": ["######.", "##...##", "##...##", "##...##", "######.", "##.##..", "##..##.", "##...##", "##...##"],
	"A": ["..###..", ".##.##.", "##...##", "##...##", "#######", "##...##", "##...##", "##...##", "##...##"],
	"Y": ["##...##", "##...##", ".##.##.", "..###..", "...#...", "...#...", "...#...", "...#...", "...#..."],
	"W": ["##...##", "##...##", "##...##", "##...##", "##.#.##", "##.#.##", "#######", "###.###", "##...##"],
	"E": ["#######", "##.....", "##.....", "##.....", "######.", "##.....", "##.....", "##.....", "#######"],
	"L": ["##.....", "##.....", "##.....", "##.....", "##.....", "##.....", "##.....", "##.....", "#######"],
}
# A small 3x5 font for the tagline.
const SMALL := {
	"H": ["#.#", "#.#", "###", "#.#", "#.#"], "O": ["###", "#.#", "#.#", "#.#", "###"],
	"L": ["#..", "#..", "#..", "#..", "###"], "D": ["##.", "#.#", "#.#", "#.#", "##."],
	"T": ["###", ".#.", ".#.", ".#.", ".#."], "E": ["###", "#..", "##.", "#..", "###"],
	"B": ["##.", "#.#", "##.", "#.#", "##."], "A": [".#.", "#.#", "###", "#.#", "#.#"],
	"C": [".##", "#..", "#..", "#..", ".##"], "N": ["##.", "#.#", "#.#", "#.#", "#.#"],
	"I": ["###", ".#.", ".#.", ".#.", "###"], "G": [".##", "#..", "#.#", "#.#", ".##"],
	"S": [".##", "#..", ".#.", "..#", "##."], "8": ["###", "#.#", "###", "#.#", "###"],
	" ": ["...", "...", "...", "...", "..."], "·": ["...", "...", ".#.", "...", "..."],
}

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	rng.seed = 7
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	_sky(img)
	_hills(img)
	var base := Vector2(W / 2.0, 128)
	_beam(img, base)
	_glow(img, base, 34.0)
	_swarm(img, base)
	_beacon(img, base)
	_keeper(img, base + Vector2(-13, 4))
	var title := _title(2)
	_vignette(img)
	img.blend_rect(title, Rect2i(Vector2i.ZERO, title.get_size()), Vector2i((W - title.get_width()) / 2, 10))
	_small_text(img, "HOLD THE BEACON · EIGHT NIGHTS", Vector2i(W / 2, 10 + title.get_height() + 2), Color("#c9cdd2"))
	var big := img.duplicate() as Image
	big.resize(W * 3, H * 3 - 1, Image.INTERPOLATE_NEAREST)
	big.save_png("res://docs/itch/cover.png")
	var logo := _title(1)
	logo.resize(logo.get_width() * 6, logo.get_height() * 6, Image.INTERPOLATE_NEAREST)
	logo.save_png("res://docs/itch/logo.png")
	print("cover and logo written")
	quit()


func _sky(img: Image) -> void:
	for y: int in range(H):
		var t := float(y) / H
		var c := Color("#05060c").lerp(Color("#1a2133"), t)
		for x: int in range(W):
			img.set_pixel(x, y, c)
	for _k: int in range(110):
		var p := Vector2i(rng.randi_range(0, W - 1), rng.randi_range(0, 95))
		img.set_pixel(p.x, p.y, Color(1, 1, 1, rng.randf_range(0.15, 0.7)))


func _hills(img: Image) -> void:
	# Two ridges of cliffs, the far one bluer.
	for layer: int in range(2):
		var top := 96 + layer * 14
		var col := Color("#151a26") if layer == 0 else Color("#0d1018")
		var h := float(top)
		for x: int in range(W):
			if x % 6 == 0:
				h = clampf(h + rng.randf_range(-4, 4), top - 8, top + 6)
			for y: int in range(int(h), H):
				img.set_pixel(x, y, col)
	# The plateau the beacon stands on.
	for y: int in range(124, H):
		for x: int in range(W):
			img.set_pixel(x, y, Color("#262b35") if (x + y) % 2 == 0 else Color("#23272f"))


func _beam(img: Image, base: Vector2) -> void:
	for y: int in range(0, int(base.y) - 16):
		var spread := 2.0 + (base.y - y) * 0.07
		for x: int in range(int(base.x - spread * 2), int(base.x + spread * 2) + 1):
			var d := absf(x - base.x) / spread
			var a := clampf(1.0 - d, 0.0, 1.0) * 0.22 * (0.4 + 0.6 * y / base.y)
			if a > 0.0:
				img.set_pixel(x, y, img.get_pixel(x, y).blend(Color(AMBER_HI, a)))


func _glow(img: Image, c: Vector2, r: float) -> void:
	for y: int in range(int(c.y - r), int(c.y + r * 0.6)):
		for x: int in range(int(c.x - r * 1.6), int(c.x + r * 1.6)):
			if x < 0 or y < 0 or x >= W or y >= H:
				continue
			var d := Vector2((x - c.x) / 1.6, (y - c.y) * 1.4).length() / r
			if d < 1.0:
				var a := (1.0 - d) * (1.0 - d) * 0.55
				img.set_pixel(x, y, img.get_pixel(x, y).blend(Color(Color("#fff1c8"), a)))


func _swarm(img: Image, base: Vector2) -> void:
	var atlas: Image = PawnAtlas.build().get_image()
	var placed: Array = []
	for k: int in range(170):
		var side := -1.0 if k % 2 == 0 else 1.0
		var x := base.x + side * rng.randf_range(30, 108)
		var y := rng.randf_range(104, H - 4.0)
		# Thicker at the edges and the front; none inside the light.
		if Vector2((x - base.x) / 1.6, (y - base.y) * 1.4).length() < 30:
			continue
		placed.append(Vector2(x, y))
	placed.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y)
	for p: Vector2 in placed:
		var kind := 0
		var r := rng.randf()
		if r > 0.93:
			kind = 1
		elif r > 0.86:
			kind = 4
		elif r > 0.8:
			kind = 2
		var frame := rng.randi_range(0, 3)
		var cell := atlas.get_region(Rect2i(frame * PawnAtlas.CELL_W, kind * PawnAtlas.CELL_H, PawnAtlas.CELL_W, PawnAtlas.CELL_H))
		var lit := clampf(1.0 - (Vector2((p.x - base.x) / 1.6, (p.y - base.y) * 1.4).length() - 30) / 50.0, 0.0, 1.0)
		var depth := clampf((p.y - 100) / 70.0, 0.0, 1.0)
		var shade := lerpf(0.82, 0.35, lit) * lerpf(1.0, 0.85, depth)
		for yy: int in range(cell.get_height()):
			for xx: int in range(cell.get_width()):
				var c := cell.get_pixel(xx, yy)
				if c.a > 0.5:
					# Eyes glow red in the dark.
					if c.get_luminance() < 0.08 and lit < 0.5 and c.a > 0.9:
						c = Color("#ff3a2a")
					else:
						c = c.darkened(shade)
					cell.set_pixel(xx, yy, c)
		img.blend_rect(cell, Rect2i(0, 0, cell.get_width(), cell.get_height()), Vector2i(p - Vector2(7, 14)))


func _beacon(img: Image, base: Vector2) -> void:
	var atlas: Image = BuildingAtlas.build().get_image()
	var r := BuildingAtlas.region(BuildingAtlas.BEACON)
	var src := atlas.get_region(Rect2i(r.position, r.size))
	src.resize(src.get_width() * 2, src.get_height() * 2, Image.INTERPOLATE_NEAREST)
	img.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(base) - Vector2i(src.get_width() / 2, src.get_height() - 6))


func _keeper(img: Image, at: Vector2) -> void:
	var fig: Image = PeopleArt.texture({"rifle": true, "gun": 1}).get_image()
	img.blend_rect(fig, Rect2i(Vector2i.ZERO, fig.get_size()), Vector2i(at) - Vector2i(fig.get_width() / 2, fig.get_height()))


func _title(scale: int) -> Image:
	var word := "GRAYWELL"
	var gw := 7
	var gap := 2
	var w := word.length() * (gw + gap) - gap + 4
	var h := 9 + 5
	var out := Image.create(w * scale, h * scale, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var x0 := 2
	for ch: String in word:
		var g: Array = GLYPHS[ch]
		for gy: int in range(9):
			var row: String = g[gy]
			for gx: int in range(gw):
				if row[gx] != "#":
					continue
				# Fill: bright top, amber middle, burnt bottom; a drop shadow below.
				var c := AMBER_HI if gy < 2 else (AMBER if gy < 6 else AMBER_LO)
				_px(out, x0 + gx, 2 + gy, c, scale)
				_px(out, x0 + gx, 2 + gy + 2, Color(INK, 0.9), scale, true)
		x0 += gw + gap
	# Outline round the letters.
	var lay := out.duplicate() as Image
	for y: int in range(h):
		for x: int in range(w):
			if lay.get_pixel(x * scale, y * scale).a > 0.0:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and lay.get_pixel(q.x * scale, q.y * scale).a > 0.95 and lay.get_pixel(q.x * scale, q.y * scale) != Color(INK, 0.9):
					_px(out, x, y, INK, scale)
					break
	return out


func _px(img: Image, x: int, y: int, c: Color, scale: int, under: bool = false) -> void:
	if x < 0 or y < 0 or x * scale >= img.get_width() or y * scale >= img.get_height():
		return
	if under and img.get_pixel(x * scale, y * scale).a > 0.0:
		return
	img.fill_rect(Rect2i(x * scale, y * scale, scale, scale), c)


func _small_text(img: Image, text: String, center: Vector2i, c: Color) -> void:
	var w := text.length() * 4 - 1
	var x := center.x - w / 2
	for ch: String in text:
		var g: Array = SMALL.get(ch, SMALL[" "])
		for gy: int in range(5):
			for gx: int in range(3):
				if String(g[gy])[gx] == "#":
					img.set_pixel(x + gx, center.y + gy, c)
					img.set_pixel(x + gx + 1, center.y + gy + 1, img.get_pixel(x + gx + 1, center.y + gy + 1).darkened(0.6))
		x += 4


func _vignette(img: Image) -> void:
	for y: int in range(H):
		for x: int in range(W):
			var d := Vector2((x - W / 2.0) / (W / 2.0), (y - H / 2.0) / (H / 2.0)).length()
			if d > 0.75:
				img.set_pixel(x, y, img.get_pixel(x, y).darkened(clampf((d - 0.75) * 0.9, 0.0, 0.5)))
