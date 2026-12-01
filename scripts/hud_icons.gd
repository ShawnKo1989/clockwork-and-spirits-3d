class_name HudIcon
extends Control
## Procedurally drawn HUD glyph (pause / play / fast-forward).
## Drawn with _draw() on purpose: the project font is NotoSansKR,
## which has no ▶ ⏸ ⏩ glyphs, and a font fallback is not reliable
## on the web export — a drawn triangle/bar looks the same on every
## platform. Colors come from the caller (active = brass, idle =
## primary/secondary) so the speed state reads at a glance.

var kind: String = "play" # "pause" | "play" | "ff"
var icon_color: Color = Color(0.949, 0.937, 0.902)


func _draw() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	var c: Color = icon_color
	match kind:
		"pause":
			var bw: float = r.size.x * 0.20
			var bh: float = r.size.y * 0.62
			var y0: float = (r.size.y - bh) * 0.5
			draw_rect(Rect2(r.size.x * 0.24, y0, bw, bh), c)
			draw_rect(Rect2(r.size.x * 0.56, y0, bw, bh), c)
		"play":
			var cx: float = r.size.x * 0.30
			var cy: float = r.size.y * 0.5
			var w: float = r.size.x * 0.44
			var h: float = r.size.y * 0.62
			draw_colored_polygon(PackedVector2Array([
				Vector2(cx, cy - h * 0.5), Vector2(cx, cy + h * 0.5),
				Vector2(cx + w, cy)]), c)
		"ff":
			var cy: float = r.size.y * 0.5
			var h: float = r.size.y * 0.62
			var w: float = r.size.x * 0.30
			for i in range(2):
				var cx: float = r.size.x * (0.20 + 0.32 * float(i))
				draw_colored_polygon(PackedVector2Array([
					Vector2(cx, cy - h * 0.5), Vector2(cx, cy + h * 0.5),
					Vector2(cx + w, cy)]), c)


func set_kind(p_kind: String) -> void:
	kind = p_kind
	queue_redraw()


func set_icon_color(c: Color) -> void:
	icon_color = c
	queue_redraw()
