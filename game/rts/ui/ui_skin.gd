class_name UiSkin
## The HUD's look, drawn in code: a colonial field terminal. Gunmetal plates
## with cut corners and a bright top edge, faint scanlines, amber trim and
## corner ticks; recessed slots for readouts; buttons like hardware keys that
## light amber when selected. Every piece is a small image used as a
## nine-patch (StyleBoxTexture), so it stays pixel-crisp at any size.

const METAL := Color("#1c1f22")
const METAL_HI := Color("#262a2e")
const EDGE := Color("#4a525a")
const EDGE_HI := Color("#7a848d")
const OUTLINE := Color("#08090a")
const SLOT := Color("#0e1012")
const AMBER := Color("#ffb63a")
const AMBER_DIM := Color("#8a5a14")
const CYAN := Color("#7ff6ff")

static var _cache := {}


## A plate: `cut` px chamfer at top-left and bottom-right, a lighter top
## edge, scanlines every other row, amber ticks in the two square corners.
static func plate(bg: Color = METAL, edge: Color = EDGE, cut: int = 4, ticks: bool = true, lines: bool = true) -> StyleBoxTexture:
	var key := "plate%s%s%d%s%s" % [bg.to_html(), edge.to_html(), cut, ticks, lines]
	if _cache.has(key):
		return _cache[key]
	var n := 16
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y: int in range(n):
		for x: int in range(n):
			if _outside(x, y, n, cut):
				continue
			var c := bg
			if lines and y % 2 == 1:
				c = bg.darkened(0.12)
			img.set_pixel(x, y, c)
	_rim(img, n, cut, edge, edge.lightened(0.25))
	if ticks:
		# Amber ticks in the top-right and bottom-left corners.
		for k: int in range(3):
			img.set_pixel(n - 2 - k, 1, AMBER)
			img.set_pixel(n - 2, 1 + k, AMBER)
			img.set_pixel(1 + k, n - 2, AMBER)
			img.set_pixel(1, n - 2 - k, AMBER)
	var sb := _nine(img, 6)
	_cache[key] = sb
	return sb


## A recessed slot for a readout: darker, the shadow on top and left.
static func slot() -> StyleBoxTexture:
	if _cache.has("slot"):
		return _cache["slot"]
	var n := 8
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(SLOT)
	for k: int in range(n):
		img.set_pixel(k, 0, OUTLINE)
		img.set_pixel(0, k, OUTLINE)
		img.set_pixel(k, n - 1, EDGE)
		img.set_pixel(n - 1, k, EDGE)
	var sb := _nine(img, 2)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	_cache["slot"] = sb
	return sb


## A hardware key. state: normal, hover, pressed, disabled.
static func key(state: String) -> StyleBoxTexture:
	var k := "key" + state
	if _cache.has(k):
		return _cache[k]
	var n := 12
	var cut := 2
	var face := Color("#2b3035")
	var rim := EDGE
	var top := EDGE_HI
	match state:
		"hover":
			face = Color("#343a40")
			top = Color("#a7b0b8")
		"pressed":
			face = Color("#4a3410")
			rim = AMBER
			top = AMBER.lightened(0.3)
		"disabled":
			face = Color("#1a1c1f")
			rim = Color("#2c3136")
			top = Color("#2c3136")
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y: int in range(n):
		for x: int in range(n):
			if not _outside(x, y, n, cut):
				# A little darker towards the bottom, like a lit key.
				img.set_pixel(x, y, face.darkened(0.15 * float(y) / n))
	_rim(img, n, cut, rim, top)
	if state == "pressed":
		# A lit strip along the bottom.
		for x: int in range(cut + 1, n - 2):
			img.set_pixel(x, n - 2, AMBER)
	var sb := _nine(img, 4)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	_cache[k] = sb
	return sb


## A hazard-striped key, amber and black diagonals behind a dark face,
## for the one button that starts the night.
static func hazard(lit: bool) -> StyleBoxTexture:
	var k := "hazard%s" % lit
	if _cache.has(k):
		return _cache[k]
	var n := 16
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var amber := AMBER if lit else AMBER.darkened(0.15)
	for y: int in range(n):
		for x: int in range(n):
			if _outside(x, y, n, 3):
				continue
			var stripe := ((x + y) / 3) % 2 == 0
			var inner := x >= 4 and x < n - 4 and y >= 4 and y < n - 4
			img.set_pixel(x, y, Color("#20170a") if inner else (amber if stripe else Color("#1a1208")))
	_rim(img, n, 3, amber.darkened(0.2), amber.lightened(0.3))
	var sb := _nine(img, 5)
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	_cache[k] = sb
	return sb


## A header tab: an amber block with a slanted end, for panel titles.
static func tab() -> StyleBoxTexture:
	if _cache.has("tab"):
		return _cache["tab"]
	var w := 12
	var h := 10
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y: int in range(h):
		for x: int in range(w - (h - 1 - y) / 2):
			img.set_pixel(x, y, AMBER if y > 0 else AMBER.lightened(0.4))
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.texture_margin_left = 2
	sb.texture_margin_right = 6
	sb.texture_margin_top = 2
	sb.texture_margin_bottom = 2
	sb.content_margin_left = 4
	sb.content_margin_right = 8
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	_cache["tab"] = sb
	return sb


## The bar fill for gauges: bright top row, segment gaps every 4 px.
static func gauge_fill(color: Color) -> StyleBoxTexture:
	var k := "fill" + color.to_html()
	if _cache.has(k):
		return _cache[k]
	var img := Image.create(4, 6, false, Image.FORMAT_RGBA8)
	img.fill(color)
	for x: int in range(4):
		img.set_pixel(x, 0, color.lightened(0.35))
		img.set_pixel(x, 5, color.darkened(0.3))
	for y: int in range(6):
		img.set_pixel(3, y, color.darkened(0.55))
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	_cache[k] = sb
	return sb


static func _outside(x: int, y: int, n: int, cut: int) -> bool:
	# Chamfers at top-left and bottom-right.
	return x + y < cut or (n - 1 - x) + (n - 1 - y) < cut


## Outline outside, a rim inside it, the top rim brighter.
static func _rim(img: Image, n: int, cut: int, rim: Color, top: Color) -> void:
	var src := img.duplicate() as Image
	for y: int in range(n):
		for x: int in range(n):
			if src.get_pixel(x, y).a == 0.0:
				continue
			var edge := false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x < 0 or q.y < 0 or q.x >= n or q.y >= n or src.get_pixel(q.x, q.y).a == 0.0:
					edge = true
			if edge:
				img.set_pixel(x, y, OUTLINE)
	var src2 := img.duplicate() as Image
	for y: int in range(n):
		for x: int in range(n):
			if src2.get_pixel(x, y).a == 0.0 or src2.get_pixel(x, y) == OUTLINE:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if src2.get_pixel(q.x, q.y) == OUTLINE:
					img.set_pixel(x, y, top if (d.y == -1 or (d.x == -1 and y < n / 2)) else rim)
					break


static func _nine(img: Image, m: int) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.texture_margin_left = m
	sb.texture_margin_right = m
	sb.texture_margin_top = m
	sb.texture_margin_bottom = m
	sb.content_margin_left = m
	sb.content_margin_right = m
	sb.content_margin_top = m - 1
	sb.content_margin_bottom = m - 1
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return sb
