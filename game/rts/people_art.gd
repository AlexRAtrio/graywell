class_name PeopleArt
## Little people, drawn pixel by pixel in code: the keeper, the crew and the
## stranded survivors. 14x18 with a dark outline. The keeper's kit shows
## the upgrades bought: a longer, glowing rifle, shoulder plates, a helmet
## and visor, lit boots, a pennant for morale.

const W := 14
const H := 18
const INK := Color("#14110f")
const SKIN := Color("#e2b08a")
const SKIN_DARK := Color("#b9845e")
const STEEL := Color("#8f969e")
const STEEL_DARK := Color("#5b6067")
const GLOW := Color("#7ff6ff")
const AMBER := Color("#ffb63a")

static var _cache := {}


## spec: suit (Color), hair (Color), gun, armour, speed, morale (0..3),
## wave (bool: an arm up), rifle (bool).
static func texture(spec: Dictionary) -> ImageTexture:
	var key := str(spec)
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var suit: Color = spec.get("suit", Color("#3f74d8"))
	var hair: Color = spec.get("hair", Color("#4a3320"))
	var armour: int = spec.get("armour", 0)
	var gun: int = spec.get("gun", 0)
	var speed: int = spec.get("speed", 0)
	var morale: int = spec.get("morale", 0)
	# Morale: a pennant on a pole behind the shoulder.
	if morale > 0:
		for y: int in range(1, 10):
			_px(img, 2, y, STEEL_DARK)
		for k: int in range(morale + 1):
			for y: int in range(1, 4 - k / 2):
				_px(img, 3 + k, y + k / 2, AMBER if k < morale else AMBER.darkened(0.3))
	# Legs and boots.
	for y: int in range(12, 16):
		_px(img, 5, y, suit.darkened(0.35))
		_px(img, 6, y, suit.darkened(0.35))
		_px(img, 7, y, suit.darkened(0.45))
		_px(img, 8, y, suit.darkened(0.45))
	var boot := Color("#2a2420")
	for x: int in [5, 6, 7, 8]:
		_px(img, x, 15, boot)
		_px(img, x, 16, boot)
	if speed > 0:
		for x: int in [5, 6, 7, 8].slice(0, mini(4, speed + 1)):
			_px(img, x, 16, GLOW)
		_px(img, 4, 16, GLOW.darkened(0.3))
	# Torso.
	for y: int in range(7, 12):
		for x: int in range(4, 10):
			_px(img, x, y, suit if x < 7 else suit.darkened(0.15))
	_px(img, 4, 11, suit.darkened(0.3))
	for x: int in range(4, 10):
		_px(img, x, 11, Color("#3a2e24"))   # belt
	_px(img, 7, 11, AMBER.darkened(0.2))
	if armour >= 3:
		for y: int in range(8, 11):
			for x: int in range(5, 9):
				_px(img, x, y, STEEL if (x + y) % 3 else STEEL_DARK)
	# Arms.
	var arm := suit.darkened(0.1)
	for y: int in range(7, 11):
		_px(img, 3, y, arm)
		_px(img, 10, y, arm.darkened(0.15))
	_px(img, 3, 11, SKIN)
	if spec.get("wave", false):
		_px(img, 10, 7, arm)
		_px(img, 11, 6, arm)
		_px(img, 12, 5, arm)
		_px(img, 12, 4, SKIN)
		_px(img, 10, 8, Color(0, 0, 0, 0))
		_px(img, 10, 9, Color(0, 0, 0, 0))
		_px(img, 10, 10, Color(0, 0, 0, 0))
	else:
		_px(img, 10, 11, SKIN)
	if armour >= 1:
		for x: int in [3, 4]:
			_px(img, x, 7, STEEL)
		for x: int in [9, 10]:
			_px(img, x, 7, STEEL_DARK)
	# Head.
	for y: int in range(2, 7):
		for x: int in range(5, 9):
			_px(img, x, y, SKIN if x < 8 else SKIN_DARK)
	_px(img, 6, 4, INK)
	_px(img, 8, 4, INK)
	for x: int in range(5, 9):
		_px(img, x, 2, hair)
	_px(img, 5, 3, hair)
	if armour >= 2:
		for x: int in range(4, 10):
			_px(img, x, 1, STEEL)
			_px(img, x, 2, STEEL_DARK)
		_px(img, 4, 3, STEEL_DARK)
		_px(img, 9, 3, STEEL_DARK)
	if armour >= 3:
		for x: int in range(5, 9):
			_px(img, x, 4, GLOW)
	# The rifle, held across the body, longer and brighter with upgrades.
	if spec.get("rifle", true) and not spec.get("wave", false):
		var length := 4 + gun
		for k: int in range(length):
			var x := 7 + k
			if x < W:
				_px(img, x, 9, STEEL_DARK if k < 2 else Color("#3c4046"))
		_px(img, 7, 10, Color("#5a3c24"))
		_px(img, 8, 10, Color("#5a3c24"))
		if gun >= 2:
			_px(img, 9, 8, STEEL)   # a scope
			_px(img, 10, 8, STEEL)
		if gun >= 3:
			_px(img, mini(W - 1, 7 + length - 1), 9, GLOW)
			_px(img, mini(W - 1, 7 + length - 2), 9, GLOW.darkened(0.3))
	_outline(img)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < W and y < H:
		img.set_pixel(x, y, c)


static func _outline(img: Image) -> void:
	var src := img.duplicate() as Image
	for y: int in range(H):
		for x: int in range(W):
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < W and q.y < H and src.get_pixel(q.x, q.y).a > 0.0 and src.get_pixel(q.x, q.y) != INK:
					img.set_pixel(x, y, INK)
					break
