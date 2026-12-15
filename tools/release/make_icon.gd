extends SceneTree
## Draws the app icon (art/icon.png, 256x256): the beacon on a gunmetal
## plate with amber trim, from the same code-drawn art as the game.
## Run: godot --headless --path . -s tools/release/make_icon.gd

func _initialize() -> void:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# The plate: rounded square, dark with a lighter rim and amber ticks.
	for y: int in range(n):
		for x: int in range(n):
			var cx := minf(x, n - 1 - x)
			var cy := minf(y, n - 1 - y)
			if cx + cy < 3:
				continue
			var edge := cx < 1 or cy < 1 or cx + cy < 4
			img.set_pixel(x, y, Color("#08090a") if edge else (Color("#1c1f22") if y % 2 == 0 else Color("#181a1d")))
	for k: int in range(4):
		img.set_pixel(n - 3 - k, 2, UiSkin.AMBER)
		img.set_pixel(n - 3, 2 + k, UiSkin.AMBER)
		img.set_pixel(2 + k, n - 3, UiSkin.AMBER)
		img.set_pixel(2, n - 3 - k, UiSkin.AMBER)
	# The beacon sprite from the building atlas, centred.
	var atlas: Image = BuildingAtlas.build().get_image()
	var r := BuildingAtlas.region(BuildingAtlas.BEACON)
	var src := atlas.get_region(Rect2i(r.position, r.size))
	img.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i((n - src.get_width()) / 2, (n - src.get_height()) / 2 + 1))
	# A glow round the lamp.
	img.resize(256, 256, Image.INTERPOLATE_NEAREST)
	img.save_png("res://art/icon.png")
	print("icon written")
	quit()
