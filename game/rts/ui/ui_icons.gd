class_name UiIcons
## Small pixel icons for the HUD and tool bar, drawn as text art (one
## character per pixel) so they stay crisp at any scale. 11x11 each.

const SIZE := 11
const COLORS := {
	"k": Color("#1d1a17"), "w": Color("#f2eee4"), "g": Color("#9aa0a6"), "G": Color("#5b6067"),
	"y": Color("#ffd23a"), "Y": Color("#c98f1c"), "r": Color("#d8483a"), "R": Color("#8a2a22"),
	"b": Color("#5aa0e0"), "B": Color("#2f5f8f"), "o": Color("#e08a3a"), "n": Color("#8a5f35"),
	"N": Color("#5a3d22"), "s": Color("#e2b08a"), "l": Color("#a6c4d4"), "t": Color("#7f8f6a"),
	"T": Color("#4f5a3c"), "p": Color("#e0409a"), "c": Color("#b3a27a"),
}

const ART := {
	"scrap": [
		"....kkk....", "..kkgggkk..", ".kgggGgggk.", ".kggkkkggk.", "kggkk.kkggk",
		"kgGk...kGgk", "kggkk.kkggk", ".kggkkkggk.", ".kgggGgggk.", "..kkgggkk..", "....kkk....",
	],
	"beacon": [
		"...kkkkk...", "...kyyyk...", "...kkkkk...", "....kgk....", "...kgkgk...",
		"...kgkgk...", "..kgk.kgk..", "..kgk.kgk..", ".kkkkkkkkk.", ".kgggggggk.", ".kkkkkkkkk.",
	],
	"power": [
		"......kkk..", ".....kyyk..", "....kyyk...", "...kyyk....", "..kyyyyykk.",
		"..kkkyyyyk.", "....kyyk...", "...kyyk....", "..kyyk.....", "..kyk......", "..kk.......",
	],
	"crew": [
		"....kkk....", "...ksssk...", "...ksssk...", "....kkk....", "..kkbbbkk..",
		".kbbbbbbbk.", ".kbkbbbkbk.", ".kbkbbbkbk.", "..kkbbbkk..", "...kBkBk...", "...kk.kk...",
	],
	"moon": [
		"...kkkk....", "..kwwwwk...", ".kwwwkk....", ".kwwk......", "kwwk.......",
		"kwwk.......", "kwwk.......", ".kwwk......", ".kwwwkk....", "..kwwwwk...", "...kkkk....",
	],
	"sun": [
		".....k.....", ".k...k...k.", "..k.kkk.k..", "...kyyyk...", "..kyyyyyk..",
		"kkkyyyyykkk", "..kyyyyyk..", "...kyyyk...", "..k.kkk.k..", ".k...k...k.", ".....k.....",
	],
	"fog": [
		"...........", "..kkkkkkk..", ".kgggggggk.", "..kkkkkkk..", "kkkkkkkk...",
		"kggggggggk.", "kkkkkkkkkk.", "..kkkkkkkk.", ".kggggggggk", "..kkkkkkkk.", "...........",
	],
	"rain": [
		"...kkkk....", "..kggggkk..", ".kggggggkk.", "kgggggggggk", "kgggggggggk",
		".kkkkkkkkk.", "..b...b...b", ".b...b...b.", "b...b...b..", "...b...b...", "..b...b....",
	],
	"snow": [
		".....k.....", "..k..w..k..", "...k.w.k...", "....kwk....", ".k..www..k.",
		"kwwwwwwwwwk", ".k..www..k.", "....kwk....", "...k.w.k...", "..k..w..k..", ".....k.....",
	],
	"alien": [
		"..k.....k..", "...k...k...", "...kkkkk...", "..kttttttk.", ".kttttttttk",
		".ktkktkkttk", ".ktkktkkttk", ".kttttttttk", "..kttttttk.", "...kTkTk...", "...kk.kk...",
	],
	"skull": [
		"...kkkkk...", "..kwwwwwk..", ".kwwwwwwwk.", ".kwkkwkkwk.", ".kwkkwkkwk.",
		".kwwwkwwwk.", "..kwwwwwk..", "...kwkwk...", "...kkkkk...", "...........", "...........",
	],
	"heart": [
		"...........", ".kkk...kkk.", "krrrk.krrrk", "krrrrkrrrrk", "krrrrrrrrrk",
		".krrrrrrrk.", "..krrrrrk..", "...krrrk...", "....krk....", ".....k.....", "...........",
	],
	"wall": [
		"...........", "kkkkkkkkkkk", "knnnknnnnnk", "kkkkkkkkkkk", "knnnnnknnnk",
		"kkkkkkkkkkk", "knnnknnnnnk", "kkkkkkkkkkk", "knnnnnknnnk", "kkkkkkkkkkk", "...........",
	],
	"gun": [
		"...........", "......kk...", ".....kGk...", "..kkkGk....", ".kcckGkcck.",
		".kcgGGggck.", ".kcggggck..", ".kccccccck.", "..kkkkkkk..", "...........", "...........",
	],
	"mg": [
		".......kk..", "......kGk..", "....kkGkk..", "...kGkGk...", ".kkkkkkkkk.",
		".kgggggggk.", ".kgkkkkkgk.", ".kgggggggk.", ".kkkkkkkkk.", "...........", "...........",
	],
	"catapult": [
		"........kk.", ".......kgk.", "......knk..", ".....knk...", "....knk....",
		"kk.knk...kk", "knkknkkkknk", "knnnnnnnnnk", "knkkkkkkknk", "kk.......kk", "...........",
	],
	"light": [
		"..kkkkkkk..", "..kyyyyyk..", "..kkkkkkk..", "....kgk....", "....kgk....",
		"....kgk....", "...kgkgk...", "..kgk.kgk..", ".kgk...kgk.", ".kk.....kk.", "...........",
	],
	"mine": [
		"...........", "...........", ".....k.....", "....krk....", "..kkkkkkk..",
		".kGGGGGGGk.", "kGGgGGGgGGk", ".kGGGGGGGk.", "..kkkkkkk..", "...........", "...........",
	],
	"repair": [
		".kk.....kk.", "kgk.....kgk", "kggk...kggk", ".kggk.kggk.", "..kggkggk..",
		"...kgggk...", "..knkkknk..", ".knk...knk.", "knk.....knk", "kk.......kk", "...........",
	],
	"sell": [
		"....kkk....", "..kkyyykk..", ".kyyYYYyyk.", ".kyYyyyyyk.", "kyyYYYyyyyk",
		"kyyyyyYyyyk", "kyyYYYyyyyk", ".kyyyYyyyk.", ".kyYYYyyyk.", "..kkyyykk..", "....kkk....",
	],
	"generator": [
		"........kk.", "........kG.", ".kkkkkkkkk.", "kttttttttk.", "kttkyktttk.",
		"ktkyyktttk.", "kttkyktttk.", "kTTTTTTTTk.", "kykykykykk.", "kkkkkkkkkk.", "...........",
	],
	"flare": [
		".....k.....", "..k..y..k..", "...kyyyk...", "..kyywyyk..", "kyyywwwyyyk",
		"..kyywyyk..", "...kyyyk...", "..k..y..k..", ".....k.....", "...........", "...........",
	],
	"charge": [
		"...........", "..kk..kk...", "..kbk.kbk..", "...kbk.kbk.", "....kbk.kbk",
		"...kbk.kbk.", "..kbk.kbk..", "..kk..kk...", "...........", "...........", "...........",
	],
	"fix": [
		"....kkk....", "....kgk....", "....kgk....", "kkkkkgkkkkk", "kgggggggggk",
		"kkkkkgkkkkk", "....kgk....", "....kgk....", "....kkk....", "...........", "...........",
	],
	"night": [
		"...........", "..kkkkkkk..", ".kRRRRRRRk.", "kRRrrrrrRRk", "kRrkkrkkrRk",
		"kRrrrrrrrRk", "kRRrkkkrRRk", ".kRRRRRRRk.", "..kkkkkkk..", "...........", "...........",
	],
	"pause": [
		"...........", "..kkk.kkk..", "..kwk.kwk..", "..kwk.kwk..", "..kwk.kwk..",
		"..kwk.kwk..", "..kwk.kwk..", "..kwk.kwk..", "..kkk.kkk..", "...........", "...........",
	],
	"speed": [
		"...........", ".kk...kk...", ".kwk..kwk..", ".kwwk.kwwk.", ".kwwwkkwwwk",
		".kwwk.kwwk.", ".kwk..kwk..", ".kk...kk...", "...........", "...........", "...........",
	],
	"help": [
		"...kkkkk...", "..kwwwwwk..", ".kwwkkkwwk.", ".kkk...kwk.", ".....kkwk..",
		"....kwwk...", "....kwk....", "....kkk....", "....kwk....", "....kkk....", "...........",
	],
	"menu": [
		"...........", ".kkkkkkkkk.", ".kwwwwwwwk.", ".kkkkkkkkk.", ".kwwwwwwwk.",
		".kkkkkkkkk.", ".kwwwwwwwk.", ".kkkkkkkkk.", "...........", "...........", "...........",
	],
	"log": [
		".kkkkkkkk..", ".kwwwwwwk..", ".kwkkkkwk..", ".kwwwwwwk..", ".kwkkkwwk..",
		".kwwwwwwk..", ".kwkkkkwk..", ".kwwwwwwk..", ".kkkkkkkk..", "...........", "...........",
	],
}

static var _cache := {}


## The icon as a texture (made once, then cached).
static func get_icon(name: String) -> ImageTexture:
	if _cache.has(name):
		return _cache[name]
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rows: Array = ART.get(name, ART["help"])
	for y: int in range(mini(rows.size(), SIZE)):
		var row: String = rows[y]
		for x: int in range(mini(row.length(), SIZE)):
			var ch := row[x]
			if COLORS.has(ch):
				img.set_pixel(x, y, COLORS[ch])
	var tex := ImageTexture.create_from_image(img)
	_cache[name] = tex
	return tex
