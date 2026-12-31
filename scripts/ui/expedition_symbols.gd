extends RefCounted
## Local vector emblems, cached at four times the HUD size.
const DESIGNS := {
	"dawn_blade": "M11 35L33 8L43 5L41 16L16 39Z M6 25L25 44 M7 42L15 34",
	"ink_bow": "M8 9Q35 1 39 39Q48 13 8 9Z M7 41L41 7 M31 7L41 7L41 17",
	"sun_coin": "M23 5L29 11L39 10L38 19L45 25L38 31L39 40L29 39L23 45L17 39L8 40L9 31L3 25L9 19L8 10L17 11Z M18 20H28V30H18Z",
	"red_thread": "M24 23C-5 -7 2 48 24 23C50 -4 50 46 24 23Z M22 26L13 43L20 38 M26 26L35 43L28 38",
	"wave_guard": "M6 10L24 4L42 10V21Q41 37 24 45Q7 37 6 21Z M11 21Q17 14 24 21T37 21 M12 29Q18 22 24 29T36 29",
	"glass_dart": "M6 40L14 22L38 7L42 10L27 35L6 40Z M14 22L27 35 M20 29L38 10",
	"rift_fang": "M34 4Q49 35 11 44L18 30Q29 22 20 10Z M19 11L34 5L40 11L25 19Z",
	"sky_spur": "M4 15L21 19L43 5L37 21L29 24L35 27L25 33L30 37L12 42Z M10 32L30 19",
	"lone_lily": "M4 13Q16 14 22 30Q17 9 24 4Q33 14 26 30Q33 12 44 13Q45 34 24 42Q3 35 4 13Z M7 37H40",
	"soul_prism": "M24 3L42 19L24 45L6 19Z M6 19L42 19 M24 4L15 19L24 45L33 19Z",
	"iron_leaf": "M39 5Q43 43 13 36Q2 11 39 5Z M6 44L33 12 M18 30L16 20 M24 23L32 23",
	"river_flask": "M17 5H31V10H27V17Q44 25 37 40Q24 47 11 40Q4 25 21 17V10H17Z M11 29Q17 25 24 29T37 29",
	"spear_tip": "M24 4L34 20L24 28L14 20Z M24 11V44 M16 26L8 40L16 38L24 29L39 36L34 27Z",
	"dove": "M5 24L18 26L10 7Q26 9 30 22Q37 14 44 24L37 26Q33 41 15 37L6 43L12 31Z",
	"shell_bell": "M6 30Q-1 11 14 14Q24 -2 34 14Q50 11 42 30L30 41H18Z M13 19L20 35 M35 19L28 35 M24 13V35",
	"star_chart": "M6 7L36 9L43 40L12 39Z M11 29L18 18L26 29L34 13 M20 18H16 M32 13H36",
	"reed_fan": "M24 42L3 15Q24 -3 45 15Z M24 40L13 11 M24 40L35 11 M24 40V8",
	"snow_pear": "M24 10C14 12 19 20 11 25C-2 46 50 50 37 25C29 20 34 12 24 10Z M24 12Q23 5 13 4 M25 12Q32 1 40 6Q36 14 25 12",
	"moon_veil": "M34 6A20 20 0 1 0 42 34Q12 38 23 6Z M32 11L34 18L42 20L34 22L32 29L30 22L23 20L30 18Z",
	"horn": "M6 7Q22 23 41 16L43 23Q20 39 26 43L10 38Q3 27 6 7Z M10 24L22 31 M13 31L18 34",
	"spirit_key": "M19 8A10 10 0 1 1 26 25L22 29L24 34L19 39L16 35L10 42L5 36L20 21Z M29 12A4 4 0 1 0 34 17Z",
	"twin_kite": "M3 14L21 23L24 14L27 23L45 14L35 31L27 30L30 43L24 37L18 43L21 30L13 31Z M23 8L24 4L26 8",
	"road_pay": "M10 4H38L34 14V42L28 38L23 43L17 38L11 43V13Z M15 13H30 M18 20H29 M18 27H24",
	"cache_map": "M4 11L17 6L31 11L44 6V37L31 42L17 37L4 42Z M17 6V37 M31 11V42 M20 18L28 28 M28 18L20 28",
	"old_purse": "M12 5L25 10L35 5L30 16Q51 40 29 43H18Q-2 39 17 16Z M13 16H34 M19 27L24 22L29 27L24 33Z",
	"hunter_permit": "M6 6L24 13L42 6V29L24 43L6 29Z M12 15L17 23L24 29L31 23L36 15 M24 18V34",
	"owl_ticket": "M6 6L24 14L42 6L39 20Q48 38 24 43Q0 38 9 20Z M12 21Q17 16 21 23 M27 23Q32 16 37 21 M20 27L24 34L28 27Z",
	"promotion_pin": "M13 6L24 13L36 6V24L24 43L13 24Z M24 16V36 M5 12L15 17 M5 21L15 26 M43 12L33 17 M43 21L33 26",
	"boss_voucher": "M8 8Q11 3 38 6L34 40H8Q3 37 8 32Z M8 32H35 M16 6V31 M22 17L27 12L32 17L27 22Z",
	"pilgrim": "M5 30L14 24L24 5L36 10L32 23L43 32L37 39L9 42Z M15 23L30 27 M9 33L37 31",
}
const SEALS := {
	"revenge": "horn",
	"pursuit": "rift_fang",
	"sunder": "spear_tip",
	"crescendo": "wave_guard",
	"noon": "sun_coin",
	"rampart": "iron_leaf",
	"veil": "moon_veil",
	"overreach": "sky_spur",
	"full_moon": "reed_fan",
	"hush": "dove",
	"focus_fire": "glass_dart",
	"outnumber": "twin_kite",
	"redoubt": "shell_bell",
	"surge": "cache_map",
	"siphon": "river_flask",
	"molt": "snow_pear",
	"rally": "soul_prism",
	"calm": "lone_lily",
	"toll": "boss_voucher",
	"blood_price": "dawn_blade",
	"tailwind": "ink_bow",
}
const PIGMENTS := ["f19663", "78cebd", "ffd260", "f69095", "8ebae7", "bd9edb"]
static var _icons: Dictionary = {}


static func icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	var seal := SEALS.has(id)
	var motif: String = SEALS.get(id, id)
	var path: String = DESIGNS.get(motif, "M24 5L42 24L24 43L6 24Z")
	var tone: String = "fff4cf" if seal else PIGMENTS[DESIGNS.keys().find(motif) % PIGMENTS.size()]
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='192' height='192' viewBox='0 0 48 48'>"
	svg += "<g stroke-linejoin='round' stroke-linecap='round' fill-rule='evenodd'>"
	if not seal:
		svg += "<path d='%s' stroke='#fff0c9' stroke-width='6'/>" % path
	svg += "<path d='%s' fill='#%s' stroke='#%s' stroke-width='%s'/></g></svg>" % [
		path, tone, "fff4cf" if seal else "412f30", "2" if seal else "3"]
	var image := Image.new()
	if image.load_svg_from_string(svg) != OK:
		push_error("无法生成图标 %s" % id)
		return null
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_icons[id] = texture
	return texture
