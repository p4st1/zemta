class_name UiFonts
extends RefCounted
## Шрифты интерфейса — одно место на всю игру (меню, HUD, магазин, окна).
##
##   title()   — заголовки: Forum (римские заглавные), чуть утолщён и разрежен;
##   body()    — основной текст: PT Sans (он же шрифт темы проекта по умолчанию,
##               project.godot → gui/theme/custom_font);
##   bold()    — жирный PT Sans: клавиши, ники, важные подписи;
##   numbers() — цифры в бою: Roboto Condensed, цифры одной ширины (таймер и золото
##               не дёргаются), узкий — больше влезает в панель.
##
## Файлы и лицензии (SIL OFL 1.1) — в assets/fonts/.

const _TITLE_FILE := preload("res://assets/fonts/Forum-Regular.ttf")
const _BODY_FILE := preload("res://assets/fonts/PT_Sans-Web-Regular.ttf")
const _BOLD_FILE := preload("res://assets/fonts/PT_Sans-Web-Bold.ttf")
const _NUMBERS_FILE := preload("res://assets/fonts/RobotoCondensed-Variable.ttf")

static var _title: Font = null
static var _numbers := {}  # толщина -> Font


static func title() -> Font:
	if _title == null:
		var variation := FontVariation.new()
		variation.base_font = _TITLE_FILE
		# Forum тонковат для мелких заголовков на тёмном фоне.
		variation.variation_embolden = 0.35
		variation.spacing_glyph = 1
		_title = variation
	return _title


static func body() -> Font:
	return _BODY_FILE


static func bold() -> Font:
	return _BOLD_FILE


## Цифры; weight — толщина 100..900 (600 — полужирный).
static func numbers(weight := 600) -> Font:
	if not _numbers.has(weight):
		var variation := FontVariation.new()
		variation.base_font = _NUMBERS_FILE
		var text_server := TextServerManager.get_primary_interface()
		variation.variation_opentype = {text_server.name_to_tag("wght"): weight}
		_numbers[weight] = variation
	return _numbers[weight]
