extends Control
## Interface principale, construite en code : barre du haut, 4 écrans, navigation du bas.

const BG := Color("e9eff4")
const INK := Color("2d3a4a")
const MUTED := Color("76839a")
const TEAL := Color("1fb5a8")
const CORAL := Color("ff7a59")
const SAND := Color("d99a2b")
const CARD := Color("f4f7fa")
const ORANGE := Color("f59b42")
const GEM := Color("9b6cff")

var coin_label: Label
var gem_label: Label
var airport_label: Label
var airport_panel: PanelContainer
var income_icon: TextureRect
var income_label: Label
var income_title: Label
var ledger_labels: Dictionary = {}  # catégorie -> [Label minute, Label total]
var passive_label: Label
var boost_button: Button
var airport_view: AirportView
var home_box: VBoxContainer
var view_overlay: VBoxContainer
var map_view: MapView
var screens: Dictionary = {}
var nav_buttons: Dictionary = {}
var upgrade_tab := "terminal"
var tab_buttons: Dictionary = {}
var cards_box: HBoxContainer
## Cartes d'amélioration par pages de 3 (flèches ou glisser du doigt), sans barre de défilement.
const CARDS_PER_PAGE := 3
var card_page := 0
var page_row: HBoxContainer
var page_label: Label
var page_prev: Button
var page_next: Button
var _swipe_from := Vector2(-1, -1)
var zone_buttons: Array = []  # un bouton par emplacement de zone (0..2)
var route_title: Label
var route_info: Label
var route_button: Button
var crew_box: VBoxContainer
var stats_values: Array = []
var chest_button: Button
var _refresh_timer := 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	theme = _make_theme()
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	root.add_child(_build_top_bar())
	var content := Control.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.clip_contents = true
	root.add_child(content)
	screens["home"] = _build_home()
	screens["routes"] = _build_routes()
	screens["crew"] = _build_crew()
	screens["stats"] = _build_stats()
	for k in screens:
		content.add_child(screens[k])
		screens[k].set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_build_nav())

	Game.changed.connect(_refresh)
	Game.airport_changed.connect(_refresh_all)
	_show("home")
	_refresh_all()
	if Game.offline_reward >= 1.0:
		_show_offline_popup()
	_maybe_screenshot()


## Outil de dev : `godot -- --screenshot=chemin.png --screen=home --wait=8 [--airport=seoul --gates=3 --zones]`
func _maybe_screenshot() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if not args.has("screenshot"):
		return
	# Les captures ne touchent pas à la sauvegarde du joueur.
	Game.disable_save = true
	if args.has("coins"):
		Game.coins = float(args["coins"])
	# --airport=id : ouvre les lignes jusqu'à cet aéroport et s'y rend.
	# --gates=n : nombre de portes ; --zones : ouvre toutes les zones commerciales.
	if args.has("airport"):
		for a in GameData.AIRPORTS:
			Game._ensure_airport(a["id"])
			if a["id"] == args["airport"]:
				break
		Game.travel_to(args["airport"])
	if args.has("gates"):
		Game.airports[Game.current_airport]["upgrades"]["gates"] = clampi(int(args["gates"]) - 1, 0, Game.upgrade_max("gates"))
	if args.has("zones"):
		for z in Game.zone_ids():
			Game.airports[Game.current_airport]["zones"][z] = true
	Game.changed.emit()
	# Pendant l'attente on ne dessine rien et le temps passe 4 fois plus vite.
	RenderingServer.render_loop_enabled = false
	Engine.time_scale = 4.0
	await get_tree().create_timer(float(args.get("wait", "6"))).timeout
	_show(args.get("screen", "home"))
	# --autobuild : plan libre, pose quelques éléments de plus.
	if args.has("autobuild") and airport_view is BuildView:
		for k in ["checkin", "security", "passport", "hall"] + Game.zone_ids() + ["plant", "plant"]:
			(airport_view as BuildView).auto_place(k)
		await get_tree().create_timer(float(args.get("wait", "6"))).timeout
	if args.has("tab"):
		_set_tab(args["tab"])
	# --place=id : plan libre, montre la pose d'un élément.
	if args.has("place") and airport_view is BuildView:
		_set_tab("plan")
		(airport_view as BuildView).start_place(args["place"])
	await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args["screenshot"])
	get_tree().quit()


func _process(delta: float) -> void:
	_refresh_timer += delta
	if _refresh_timer >= 0.25:
		_refresh_timer = 0.0
		_refresh()


# --- Thème -----------------------------------------------------------------

func _sb(c: Color, radius := 16, pad := 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	sb.anti_aliasing = true
	return sb


## Style en relief : tranche plus foncée en bas, qui s'écrase quand on appuie.
func _relief(c: Color, radius := 15, pad := 10, pressed := false) -> StyleBoxFlat:
	var sb := _sb(c, radius, pad)
	sb.border_width_bottom = 2 if pressed else 5
	sb.border_color = c.darkened(0.26)
	sb.content_margin_bottom = pad * 0.6 + (0 if pressed else 4)
	sb.content_margin_top = pad * 0.6 + (4 if pressed else 0)
	if pressed:
		sb.expand_margin_top = -3
	return sb


func _style_button(b: Control, c: Color) -> void:
	b.add_theme_stylebox_override("normal", _relief(c))
	b.add_theme_stylebox_override("hover", _relief(c.lightened(0.06)))
	b.add_theme_stylebox_override("pressed", _relief(c.darkened(0.08), 15, 10, true))


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = Art.font()
	t.default_font_size = 22
	t.set_color("font_color", "Label", INK)
	t.set_stylebox("normal", "Button", _relief(TEAL))
	t.set_stylebox("hover", "Button", _relief(TEAL.lightened(0.06)))
	t.set_stylebox("pressed", "Button", _relief(TEAL.darkened(0.08), 15, 10, true))
	t.set_stylebox("disabled", "Button", _relief(Color("ccd4de")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_constant("icon_max_width", "Button", 26)
	t.set_constant("h_separation", "Button", 7)
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		t.set_color(s, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("66738a"))
	t.set_color("icon_disabled_color", "Button", Color(1, 1, 1, 0.6))
	t.set_stylebox("panel", "PanelContainer", _card_sb(Color.WHITE, 22, 14))
	# Fenêtres (bon retour, confirmation)
	t.set_stylebox("panel", "AcceptDialog", _sb(Color.WHITE, 0, 22))
	var frame := _sb(TEAL, 20, 0)
	frame.set_expand_margin_all(8)
	frame.expand_margin_top = 46
	frame.shadow_color = Color(0.1, 0.16, 0.25, 0.3)
	frame.shadow_size = 14
	t.set_stylebox("embedded_border", "Window", frame)
	t.set_stylebox("embedded_unfocused_border", "Window", frame)
	t.set_constant("title_height", "Window", 42)
	t.set_font_size("title_font_size", "Window", 22)
	t.set_font("title_font", "Window", Art.font())
	t.set_color("title_color", "Window", Color.WHITE)
	t.set_icon("close", "Window", ImageTexture.new())
	t.set_icon("close_pressed", "Window", ImageTexture.new())
	return t


## Carte blanche avec une fine tranche en bas.
func _card_sb(c: Color, radius: int, pad: int) -> StyleBoxFlat:
	var sb := _sb(c, radius, pad)
	sb.shadow_color = Color("c3d0dc")
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(0, 4)
	return sb


func _icon(name_: String, size_: float, mod := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Art.icon(name_)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size_, size_)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.modulate = mod
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## Pastille colorée avec une icône blanche.
func _badge(name_: String, c: Color, size_ := 44.0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _relief(c, 12, 0)
	sb.border_width_bottom = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(size_, size_)
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var i := _icon(name_, size_ * 0.66)
	i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.add_child(i)
	return p


## En-tête d'une carte : pastille, titre (2 lignes au plus) et niveau.
func _card_head(icon_name: String, title: String, color: Color) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	h.add_child(_badge(icon_name, color))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	var tl := _label(title, 17)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.add_theme_constant_override("line_spacing", -5)
	v.add_child(tl)
	var lvl := _label("", 15, MUTED)
	lvl.name = "Lv"
	v.add_child(lvl)
	h.add_child(v)
	return h


## Icône collée au texte d'un bouton (l'icône standard reste au bord du bouton).
func _inline_icon(b: Button, name_: String, size_: float) -> void:
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = (b.get_theme_stylebox(st) if b.has_theme_stylebox_override(st) else theme.get_stylebox(st, "Button")).duplicate()
		sb.content_margin_left += size_ + 7.0
		b.add_theme_stylebox_override(st, sb)
	b.draw.connect(func():
		var tw := b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x
		var x := (b.size.x - size_ - 7.0 - tw) * 0.5
		var y := (b.size.y - 4.0 - size_) * 0.5 + (2.0 if b.button_pressed or b.is_pressed() else 0.0)
		b.draw_texture_rect(Art.icon(name_), Rect2(x, y, size_, size_), false, Color(1, 1, 1, 0.55 if b.disabled else 1.0)))


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _panel(c: Color = Color.WHITE, radius := 22) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _card_sb(c, radius, 14))
	return p


func _label(text: String, size := 22, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l


func _button(text: String, color := TEAL, size := 22) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	if color != TEAL:
		_style_button(b, color)
	return b


# --- Barre du haut ---------------------------------------------------------

func _build_top_bar() -> Control:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	m.add_theme_constant_override("margin_top", 36)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	m.add_child(h)
	var coin_p := _panel(Color.WHITE, 20)
	coin_label = _label("0", 26)
	coin_p.add_child(_with_icon(coin_label, "ic_piece"))
	h.add_child(coin_p)
	var gem_p := _panel(Color.WHITE, 20)
	gem_label = _label("0", 26)
	gem_p.add_child(_with_icon(gem_label, "ic_gemme"))
	h.add_child(gem_p)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	airport_panel = _panel(INK, 20)
	var ap := airport_panel
	airport_label = _label("Lyon", 25, Color.WHITE)
	ap.add_child(_with_icon(airport_label, "ic_lignes", 26))
	h.add_child(ap)
	return m


func _with_icon(l: Label, icon_name: String, size_ := 30.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 7)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(_icon(icon_name, size_))
	h.add_child(l)
	return h


# --- Écran Aéroport ---------------------------------------------------------

func _build_home() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	home_box = v

	# Revenus/min + boost, en surimpression en haut à droite
	var overlay := VBoxContainer.new()
	view_overlay = overlay
	overlay.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	overlay.position = Vector2(-230, 10)
	overlay.custom_minimum_size = Vector2(216, 0)
	overlay.add_theme_constant_override("separation", 6)
	var ip := _panel(Color.WHITE, 18)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 0)
	income_title = _label("Revenus / min", 16, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	iv.add_child(income_title)
	income_label = _label("0", 28, INK, HORIZONTAL_ALIGNMENT_CENTER)
	var ih := _with_icon(income_label, "ic_piece", 28)
	iv.add_child(ih)
	passive_label = _label("", 14, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	iv.add_child(passive_label)
	ip.add_child(iv)
	overlay.add_child(ip)
	boost_button = _button("Boost ×2", CORAL, 20)
	_inline_icon(boost_button, "ic_eclair", 22)
	boost_button.pressed.connect(func(): Game.activate_boost())
	overlay.add_child(boost_button)

	# Boutons d'ouverture des zones commerciales verrouillées
	for i in GameData.ZONE_TIERS.size():
		var b := _button("", SAND, 18)
		_inline_icon(b, "ic_piece", 22)
		b.pressed.connect(func(): Game.buy_zone(Game.zone_ids()[i]))
		zone_buttons.append(b)
	_ensure_view()

	# Panneau d'améliorations
	var panel := _panel(Color.WHITE, 26)
	var pm := MarginContainer.new()
	pm.add_theme_constant_override("margin_left", 8)
	pm.add_theme_constant_override("margin_right", 8)
	pm.add_child(panel)
	v.add_child(pm)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	panel.add_child(pv)
	var tab_bg := PanelContainer.new()
	tab_bg.add_theme_stylebox_override("panel", _tab_sb(Color("e4ebf2"), 14, 4))
	pv.add_child(tab_bg)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 2)
	tab_bg.add_child(tabs)
	for t in [["plan", "Plan"], ["comptes", "Comptes"], ["terminal", "Terminal"], ["avion", "Avion"], ["bus", "Bus"], ["commerces", "Commerces"]]:
		var b := _button(t[1], TEAL, 17)
		b.custom_minimum_size = Vector2(0, 38)
		for st in ["normal", "hover"]:
			b.add_theme_stylebox_override(st, _tab_sb(Color.TRANSPARENT, 11, 4))
		for st in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, _tab_sb(Color.WHITE, 11, 4))
		for fc in ["font_color", "font_hover_color", "font_focus_color"]:
			b.add_theme_color_override(fc, MUTED)
		for fc in ["font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(fc, TEAL.darkened(0.28))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.pressed.connect(func(): _set_tab(t[0]))
		tabs.add_child(b)
		tab_buttons[t[0]] = b
	cards_box = HBoxContainer.new()
	# Hauteur fixe pour tous les onglets : la vue du terminal ne change pas de taille.
	# Sans changement de page, les cartes prennent toute la hauteur.
	var lower := VBoxContainer.new()
	lower.custom_minimum_size = Vector2(0, 236)
	lower.add_theme_constant_override("separation", 10)
	pv.add_child(lower)
	cards_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_box.add_theme_constant_override("separation", 9)
	lower.add_child(cards_box)
	page_row = HBoxContainer.new()
	page_row.add_theme_constant_override("separation", 10)
	lower.add_child(page_row)
	page_prev = _button("‹  Précédent", Color("8a96a6"), 19)
	page_prev.custom_minimum_size = Vector2(190, 46)
	page_prev.pressed.connect(func(): _turn_page(-1))
	page_row.add_child(page_prev)
	page_label = _label("", 19, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	page_row.add_child(page_label)
	page_next = _button("Suivant  ›", Color("8a96a6"), 19)
	page_next.custom_minimum_size = Vector2(190, 46)
	page_next.pressed.connect(func(): _turn_page(1))
	page_row.add_child(page_next)
	return v


func _tab_sb(c: Color, radius: int, pad: int) -> StyleBoxFlat:
	var sb := _sb(c, radius, pad)
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _page_count() -> int:
	return maxi(1, ceili(cards_box.get_child_count() / float(CARDS_PER_PAGE)))


func _turn_page(d: int) -> void:
	card_page = clampi(card_page + d, 0, _page_count() - 1)
	_show_page()


func _show_page() -> void:
	var n := _page_count()
	card_page = clampi(card_page, 0, n - 1)
	var cards := cards_box.get_children()
	for i in cards.size():
		cards[i].visible = int(i / CARDS_PER_PAGE) == card_page
	page_row.visible = n > 1
	page_label.text = "%d / %d" % [card_page + 1, n]
	page_prev.disabled = card_page == 0
	page_next.disabled = card_page >= n - 1


## Glisser le doigt à gauche ou à droite sur les cartes change de page.
func _input(event: InputEvent) -> void:
	if cards_box == null or not cards_box.is_visible_in_tree() or _page_count() < 2:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var area := cards_box.get_global_rect()
		if event.pressed:
			_swipe_from = event.position if area.has_point(event.position) else Vector2(-1, -1)
		elif _swipe_from.x >= 0.0:
			var d: Vector2 = event.position - _swipe_from
			_swipe_from = Vector2(-1, -1)
			if absf(d.x) > 70.0 and absf(d.x) > absf(d.y) * 1.5:
				_turn_page(-1 if d.x > 0.0 else 1)


## Vue du terminal : plan fixe, ou plan libre à partir de la 3e ligne ouverte.
func _ensure_view() -> void:
	var want_free := Game.is_free_build()
	if airport_view != null and (airport_view is BuildView) == want_free:
		return
	if airport_view != null:
		view_overlay.reparent(home_box, false)
		for b in zone_buttons:
			b.reparent(home_box, false)
		airport_view.queue_free()
		home_box.remove_child(airport_view)
	var old_size := airport_view.size if airport_view != null else Vector2.ZERO
	airport_view = BuildView.new() if want_free else AirportView.new()
	# Taille provisoire jusqu'au prochain placement du conteneur.
	airport_view.size = old_size
	airport_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	airport_view.clip_contents = true
	home_box.add_child(airport_view)
	home_box.move_child(airport_view, 0)
	for c in [view_overlay] + zone_buttons:
		if c.get_parent() != null:
			c.reparent(airport_view, false)
		else:
			airport_view.add_child(c)
	view_overlay.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	view_overlay.position = Vector2(-230, 10)
	airport_view.resized.connect(_place_zone_buttons, CONNECT_DEFERRED)
	if want_free:
		upgrade_tab = "plan"
	elif upgrade_tab == "plan":
		upgrade_tab = "terminal"


func _place_zone_buttons() -> void:
	if airport_view is BuildView:
		return
	var ids := Game.zone_ids()
	for i in zone_buttons.size():
		var r: Rect2 = airport_view.zone_rects.get(ids[i], Rect2())
		var b: Button = zone_buttons[i]
		b.size = Vector2(minf(r.size.x - 16, 180), 40)
		b.position = Vector2(r.get_center().x - b.size.x * 0.5, r.end.y - 50)


func _set_tab(t: String) -> void:
	upgrade_tab = t
	card_page = 0
	_rebuild_cards()


func _rebuild_cards() -> void:
	for c in cards_box.get_children():
		cards_box.remove_child(c)
		c.queue_free()
	var free := Game.is_free_build()
	if (upgrade_tab == "comptes" and not Game.has_ledger()) or (upgrade_tab == "plan" and not free):
		upgrade_tab = "terminal"
	if airport_view is BuildView:
		(airport_view as BuildView).set_edit_mode(upgrade_tab == "plan")
	if upgrade_tab == "plan":
		_build_plan_cards()
	if upgrade_tab == "comptes":
		_build_ledger()
	for k in GameData.UPGRADE_ORDER:
		if GameData.UPGRADES[k]["tab"] != upgrade_tab or Game.upgrade_hidden(k):
			continue
		var card := _panel(CARD, 18)
		card.custom_minimum_size = Vector2(212, 0)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.set_meta("key", k)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)
		v.add_child(_card_head("ic_" + k, GameData.UPGRADES[k]["name"], ORANGE))
		var bar := ProgressBar.new()
		bar.name = "Bar"
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 9)
		bar.max_value = 1.0
		bar.step = 0.001
		bar.add_theme_stylebox_override("background", _sb(Color("dde5ed"), 5, 0))
		bar.add_theme_stylebox_override("fill", _sb(TEAL.darkened(0.1), 5, 0))
		v.add_child(bar)
		v.add_child(_spacer())
		var eff := _label("", 20, TEAL.darkened(0.25), HORIZONTAL_ALIGNMENT_CENTER)
		eff.name = "Eff"
		eff.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eff.add_theme_constant_override("line_spacing", -4)
		v.add_child(eff)
		v.add_child(_spacer())
		var b := _button("", TEAL, 23)
		_inline_icon(b, "ic_piece", 26)
		b.name = "Buy"
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(func(): Game.buy_upgrade(k))
		v.add_child(b)
		cards_box.add_child(card)
	for t in tab_buttons:
		tab_buttons[t].button_pressed = t == upgrade_tab
		tab_buttons[t].visible = (t != "plan" or free) and (t != "comptes" or Game.has_ledger())
	_show_page()
	_refresh()


## Onglet Plan : éléments à poser (postes, salles, commerces, décor).
func _plan_items() -> Array:
	var out := []
	for k in GameData.BUILD_ORDER:
		if k == "passport" and not Game.airport_def()["passport"]:
			continue
		out.append(k)
		if k == "hall":
			out += Game.zone_ids()
	return out


func _build_plan_cards() -> void:
	for k in _plan_items():
		var card := _panel(CARD, 18)
		card.custom_minimum_size = Vector2(212, 0)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.set_meta("build", k)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)
		var shop: bool = GameData.ZONES.has(k)
		v.add_child(_card_head("ic_shop" if shop else "ic_" + k,
			GameData.ZONES[k]["name"] if shop else GameData.BUILD_ITEMS[k]["short"], GameData.ZONES[k]["color"] if shop else ORANGE))
		var desc: String = "Commerce" if GameData.ZONES.has(k) else GameData.BUILD_ITEMS[k]["desc"]
		v.add_child(_label(desc, 16, TEAL.darkened(0.25)))
		if Game.has_ledger():
			v.add_child(_label("Coût : %s / min" % GameData.fmt(Game.item_upkeep(k)), 15, CORAL.darkened(0.15)))
		v.add_child(_spacer())
		var b := _button("", CORAL, 20)
		_inline_icon(b, "ic_piece", 26)
		b.name = "Buy"
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(func(): (airport_view as BuildView).start_place(k))
		v.add_child(b)
		cards_box.add_child(card)


## Onglet Comptes : recettes et dépenses de la dernière minute et depuis l'ouverture.
func _build_ledger() -> void:
	ledger_labels.clear()
	var card := _panel(CARD, 18)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	card.add_child(h)
	for side in [["RECETTES", GameData.LEDGER_INCOME, TEAL.darkened(0.2)], ["DÉPENSES", GameData.LEDGER_EXPENSE, CORAL.darkened(0.15)]]:
		var g := GridContainer.new()
		g.columns = 3
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_theme_constant_override("h_separation", 8)
		g.add_theme_constant_override("v_separation", 7)
		h.add_child(g)
		g.add_child(_label(side[0], 14, side[2]))
		g.add_child(_label("/ min", 14, MUTED, HORIZONTAL_ALIGNMENT_RIGHT))
		g.add_child(_label("total", 14, MUTED, HORIZONTAL_ALIGNMENT_RIGHT))
		for c in side[1]:
			var name_l := _label(c[1], 16)
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_l.clip_text = true
			name_l.custom_minimum_size = Vector2(90, 0)
			g.add_child(name_l)
			var m := _label("", 16, INK, HORIZONTAL_ALIGNMENT_RIGHT)
			var tot := _label("", 16, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
			g.add_child(m)
			g.add_child(tot)
			ledger_labels[c[0]] = [m, tot]
		var res := _label("", 17, side[2])
		g.add_child(res)
		g.add_child(_label("", 17, side[2], HORIZONTAL_ALIGNMENT_RIGHT))
		g.add_child(_label("", 17, side[2], HORIZONTAL_ALIGNMENT_RIGHT))
		ledger_labels["_" + side[0]] = [g.get_child(g.get_child_count() - 2), g.get_child(g.get_child_count() - 1), res]
	cards_box.add_child(card)


func _refresh_ledger() -> void:
	if ledger_labels.is_empty() or not is_instance_valid(ledger_labels.values()[0][0]):
		return
	var minute := Game.ledger_minute()
	var totals := Game.ledger_totals()
	# Les dépenses récurrentes s'affichent à leur rythme actuel, même au tout début.
	for it in Game.upkeep_items():
		minute[it[0]] = -float(it[2])
	for side in [["RECETTES", GameData.LEDGER_INCOME, 1.0], ["DÉPENSES", GameData.LEDGER_EXPENSE, -1.0]]:
		var sm := 0.0
		var st := 0.0
		for c in side[1]:
			var m: float = float(minute.get(c[0], 0.0)) * float(side[2])
			var t: float = float(totals.get(c[0], 0.0)) * float(side[2])
			sm += m
			st += t
			ledger_labels[c[0]][0].text = GameData.fmt(maxf(0.0, m))
			ledger_labels[c[0]][1].text = GameData.fmt(maxf(0.0, t))
		var row: Array = ledger_labels["_" + side[0]]
		row[0].text = GameData.fmt(maxf(0.0, sm))
		row[1].text = GameData.fmt(maxf(0.0, st))
		row[2].text = "Total"


# --- Écran Lignes ------------------------------------------------------------

func _build_routes() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	map_view = MapView.new()
	map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_view.selected.connect(func(_id): _refresh_routes())
	v.add_child(map_view)
	var m := MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	v.add_child(m)
	var p := _panel()
	m.add_child(p)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	p.add_child(pv)
	route_title = _label("", 30, INK, HORIZONTAL_ALIGNMENT_CENTER)
	pv.add_child(route_title)
	route_info = _label("", 19, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	route_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(route_info)
	route_button = _button("", CORAL, 24)
	route_button.custom_minimum_size = Vector2(0, 66)
	route_button.pressed.connect(_on_route_pressed)
	pv.add_child(route_button)
	return v


func _on_route_pressed() -> void:
	var id := map_view.selected_id
	if Game.is_open(id):
		Game.travel_to(id)
		_show("home")
	elif Game.open_airport(id):
		_show("home")


func _refresh_routes() -> void:
	var id := map_view.selected_id
	var d := GameData.airport_def(id)
	route_title.text = String(d["name"])
	var extras := "%d portes" % int(d["gates"])
	if d["passport"]:
		extras += "   •   vols internationaux"
	if GameData.is_free_build(id):
		extras += "\nPlan libre : placez vous-même guichets, salles et commerces"
	route_info.text = "Revenus ×%s   •   +%d gemmes à l'ouverture\n%s" % [GameData.fmt(d["mult"]), d["gems"], extras]
	if id == Game.current_airport:
		route_button.text = "Vous êtes ici"
		route_button.disabled = true
	elif Game.is_open(id):
		route_button.text = "S'y rendre"
		route_button.disabled = false
	elif Game.can_open(id):
		route_button.text = "Ouvrir la ligne  •  " + GameData.fmt(d["open_cost"])
		route_button.disabled = Game.coins < d["open_cost"]
	else:
		route_button.text = "Ouvrez d'abord la ligne précédente"
		route_button.disabled = true


# --- Écran Équipage --------------------------------------------------------

func _build_crew() -> Control:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 16)
	crew_box = VBoxContainer.new()
	crew_box.add_theme_constant_override("separation", 14)
	m.add_child(crew_box)
	crew_box.add_child(_label("Équipage", 34))
	crew_box.add_child(_label("Recrutez avec des gemmes. Les bonus s'appliquent à tous vos aéroports.", 19, MUTED))
	crew_box.get_child(1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for k in GameData.CREW_ORDER:
		var p := _panel()
		p.set_meta("key", k)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		p.add_child(h)
		h.add_child(_icon("equipe_" + k, 78))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(_label(GameData.CREW[k]["name"], 24))
		v.add_child(_label(GameData.CREW[k]["desc"], 18, MUTED))
		var lv := _label("", 18, TEAL.darkened(0.2))
		lv.name = "Lv"
		v.add_child(lv)
		h.add_child(v)
		var b := _button("", GEM.darkened(0.38), 23)
		b.name = "Buy"
		_inline_icon(b, "ic_gemme", 26)
		b.custom_minimum_size = Vector2(118, 62)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func(): Game.buy_crew(k))
		h.add_child(b)
		crew_box.add_child(p)
	return m


# --- Écran Stats -----------------------------------------------------------

func _build_stats() -> Control:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 16)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	v.add_child(_label("Statistiques", 34))
	var p := _panel()
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	p.add_child(rows)
	stats_values.clear()
	for it in [["ic_seats", "Passagers transportés", TEAL], ["ic_aeroport", "Vols", CORAL], ["ic_ticket", "Pièces gagnées", ORANGE], ["ic_lignes", "Aéroports ouverts", GEM]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		h.add_child(_badge(it[0], it[2]))
		var nl := _label(it[1], 21)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(nl)
		var val := _label("", 24, it[2].darkened(0.22), HORIZONTAL_ALIGNMENT_RIGHT)
		h.add_child(val)
		stats_values.append(val)
		rows.add_child(h)
	v.add_child(p)
	chest_button = _button("", GEM, 20)
	_inline_icon(chest_button, "ic_coffre", 34)
	chest_button.custom_minimum_size = Vector2(0, 68)
	chest_button.pressed.connect(func(): Game.open_chest())
	v.add_child(chest_button)
	var reset := _button("Réinitialiser la partie", Color("c0504d"), 20)
	reset.pressed.connect(_confirm_reset)
	v.add_child(reset)
	return m


func _confirm_reset() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Confirmation"
	d.dialog_text = "Effacer toute la progression ?"
	d.ok_button_text = "Effacer"
	d.cancel_button_text = "Annuler"
	d.confirmed.connect(func(): Game.reset_game())
	d.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(d)
	d.popup_centered(Vector2i(560, 220))


# --- Navigation ------------------------------------------------------------

func _build_nav() -> Control:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	m.add_theme_constant_override("margin_bottom", 22)
	var p := _panel(Color.WHITE, 26)
	m.add_child(p)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	p.add_child(h)
	for it in [["routes", "Lignes"], ["home", "Aéroport"], ["crew", "Équipage"], ["stats", "Stats"]]:
		var b := Button.new()
		b.text = it[1]
		b.toggle_mode = true
		b.icon = Art.icon({"routes": "ic_lignes", "home": "ic_aeroport", "crew": "ic_equipage", "stats": "ic_stats"}[it[0]])
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 34)
		b.add_theme_constant_override("v_separation", 0)
		for ic in ["icon_normal_color", "icon_hover_color"]:
			b.add_theme_color_override(ic, MUTED)
		for ic in ["icon_pressed_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(ic, TEAL.darkened(0.2))
		b.custom_minimum_size = Vector2(0, 64)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_stylebox_override("normal", _sb(Color.WHITE, 18))
		b.add_theme_stylebox_override("hover", _sb(Color("f2f5f8"), 18))
		b.add_theme_stylebox_override("pressed", _sb(Color("dff4f1"), 18))
		b.add_theme_stylebox_override("hover_pressed", _sb(Color("dff4f1"), 18))
		for s in ["font_color", "font_hover_color"]:
			b.add_theme_color_override(s, MUTED)
		b.add_theme_color_override("font_pressed_color", TEAL.darkened(0.2))
		b.add_theme_color_override("font_hover_pressed_color", TEAL.darkened(0.2))
		b.pressed.connect(func(): _show(it[0]))
		h.add_child(b)
		nav_buttons[it[0]] = b
	return m


func _show(name_: String) -> void:
	for k in screens:
		screens[k].visible = k == name_
		nav_buttons[k].button_pressed = k == name_ if nav_buttons.has(k) else false
	if name_ == "routes":
		map_view.selected_id = Game.current_airport
		# Présélectionne la prochaine ligne à ouvrir
		for a in GameData.AIRPORTS:
			if Game.can_open(a["id"]):
				map_view.selected_id = a["id"]
				break
		_refresh_routes()
	_refresh()


# --- Rafraîchissement ------------------------------------------------------

func _refresh_all() -> void:
	_ensure_view()
	_rebuild_cards()
	_place_zone_buttons()
	_refresh()


func _refresh() -> void:
	if coin_label == null:
		return
	coin_label.text = GameData.fmt(Game.coins)
	gem_label.text = str(Game.gems)
	airport_label.text = Game.airport_def()["name"]
	var accent: Color = Game.airport_def()["accent"]
	if airport_panel.get_meta("accent", Color.BLACK) != accent:
		airport_panel.set_meta("accent", accent)
		airport_panel.add_theme_stylebox_override("panel", _card_sb(accent.darkened(0.08), 20, 14))
	if Game.has_ledger():
		# Bénéfice : recettes moins dépenses récurrentes et achats de la dernière minute.
		var net := 0.0
		var minute := Game.ledger_minute()
		for it in Game.upkeep_items():
			minute[it[0]] = -float(it[2])
		for c in minute:
			net += float(minute[c])
		income_title.text = "Bénéfice / min"
		income_label.text = ("-" if net < 0.0 else "") + GameData.fmt(absf(net))
		income_label.add_theme_color_override("font_color", CORAL.darkened(0.2) if net < 0.0 else INK)
		_refresh_ledger()
	else:
		income_title.text = "Revenus / min"
		income_label.text = GameData.fmt(Game.income_per_min)
		income_label.add_theme_color_override("font_color", INK)
	var passive := Game.passive_income_per_min() * Game.boost_mult()
	passive_label.visible = passive > 0.0
	passive_label.text = "+%s autres aéroports" % GameData.fmt(passive)
	var t := Game.now()
	if Game.boost_active():
		boost_button.text = "×2 actif  %s" % _mmss(Game.boost_until - t)
		boost_button.disabled = true
	elif t < Game.boost_ready_at:
		boost_button.text = "Boost dans %s" % _mmss(Game.boost_ready_at - t)
		boost_button.disabled = true
	else:
		boost_button.text = "Boost ×2 · 3 min"
		boost_button.disabled = false
	var ids := Game.zone_ids()
	for i in zone_buttons.size():
		var z: String = ids[i]
		var b: Button = zone_buttons[i]
		b.visible = not Game.zone_open(z) and not (airport_view is BuildView)
		b.text = GameData.fmt(Game.zone_cost(z))
		b.disabled = Game.coins < Game.zone_cost(z)
	for card in cards_box.get_children():
		if card.has_meta("build"):
			var bk: String = card.get_meta("build")
			var blv: Label = card.find_child("Lv", true, false)
			var bb: Button = card.find_child("Buy", true, false)
			blv.text = "Posés : %d / %d" % [Game.build_count(bk), Game.build_max(bk)]
			if Game.build_maxed(bk):
				bb.text = "Posé" if GameData.ZONES.has(bk) else "MAX"
				bb.disabled = true
			else:
				bb.text = "Placer " + GameData.fmt(Game.build_cost(bk))
				bb.disabled = Game.coins < Game.build_cost(bk)
			continue
		if not card.has_meta("key"):
			continue
		var k: String = card.get_meta("key")
		var lv: Label = card.find_child("Lv", true, false)
		var eff: Label = card.find_child("Eff", true, false)
		var b: Button = card.find_child("Buy", true, false)
		lv.text = "Niveau %d / %d" % [Game.lv(k), Game.upgrade_max(k)]
		var bar: ProgressBar = card.find_child("Bar", true, false)
		bar.value = Game.lv(k) / float(maxi(1, Game.upgrade_max(k)))
		if Game.upgrade_maxed(k):
			eff.text = "Maximum atteint"
			b.text = "MAX"
			b.disabled = true
		else:
			eff.text = GameData.upgrade_label(k, Game.lv(k))
			b.text = GameData.fmt(Game.upgrade_cost(k))
			b.disabled = Game.coins < Game.upgrade_cost(k)
	for p in crew_box.get_children():
		if not p.has_meta("key"):
			continue
		var k: String = p.get_meta("key")
		var lv: Label = p.find_child("Lv", true, false)
		var b: Button = p.find_child("Buy", true, false)
		lv.text = "Niveau %d / %d" % [Game.crew_lv(k), GameData.CREW[k]["max"]]
		if Game.crew_maxed(k):
			b.text = "MAX"
			b.disabled = true
		else:
			var c := GameData.crew_cost(k, Game.crew_lv(k))
			b.text = str(c)
			b.disabled = Game.gems < c
	var st := [GameData.fmt(Game.stats["pax"]), GameData.fmt(Game.stats["flights"]), GameData.fmt(Game.stats["earned"]),
		"%d / %d" % [Game.airports.size(), GameData.AIRPORTS.size()]]
	for i in stats_values.size():
		stats_values[i].text = st[i]
	if Game.chest_ready():
		chest_button.text = "Ouvrir le coffre : +%d gemmes" % GameData.CHEST_GEMS
		chest_button.disabled = false
	else:
		chest_button.text = "Prochain coffre dans %s" % _mmss(Game.chest_ready_at - t)
		chest_button.disabled = true
	if screens.has("routes") and screens["routes"].visible:
		_refresh_routes()


func _mmss(s: float) -> String:
	var n := maxi(0, int(s))
	if n >= 3600:
		return "%dh%02d" % [n / 3600, (n % 3600) / 60]
	return "%d:%02d" % [n / 60, n % 60]


func _show_offline_popup() -> void:
	var d := AcceptDialog.new()
	d.title = "Bon retour !"
	d.dialog_text = "Pendant votre absence (%s), vos terminaux ont rapporté\n%s pièces." % [
		_mmss(Game.offline_seconds), GameData.fmt(Game.offline_reward)]
	d.ok_button_text = "Récupérer"
	d.confirmed.connect(func(): Game.claim_offline())
	d.canceled.connect(func(): Game.claim_offline())
	d.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(d)
	d.popup_centered(Vector2i(600, 260))
