// theme.c3: colours, metrics and fonts for croaqd's macOS-style UI.
//
// Everything visual that is a "value" lives here: palette entries, sizes and
// fonts. Widgets in widgets.c3 only read from `theme`, so restyling the app
// (or swapping in hand-drawn art later) never needs to touch widget logic.
//
// The look follows Apple's Human Interface Guidelines for macOS: macOS
// dynamic system colours (label, secondaryLabel, separator, controlAccent and
// friends), the macOS built-in text styles (13 pt body), System Settings-style
// form boxes, and capsule-shaped controls. Colours are solid where widgets
// blend them, so a disabled-row veil never lightens a row.
module croaqd::ui;
import std::math;
import raylib6::rl;

enum Appearance
{
	DARK,
	LIGHT,
}

// One full set of colours for an appearance.
struct Palette
{
	RLColor window_bg;         // Content area behind the form boxes (windowBackgroundColor)
	RLColor sidebar_bg;        // Floating sidebar panel
	RLColor sidebar_border;    // Hairline around the sidebar panel
	RLColor group_bg;          // Rows inside a form box
	RLColor group_border;      // Hairline around a form box
	RLColor group_pressed;     // Row background while the mouse is held on it
	RLColor separator;         // Hairlines between rows (separatorColor)
	RLColor label;             // Primary text (labelColor)
	RLColor secondary_label;   // Values, footers, descriptions (secondaryLabelColor)
	RLColor tertiary_label;    // Disabled text and glyphs (tertiaryLabelColor)
	RLColor accent;            // controlAccentColor: selection, switches, default buttons
	RLColor on_accent;         // Text drawn on top of the accent colour
	RLColor control_bg;        // Push button and pop-up button bezel (controlColor)
	RLColor control_pressed;   // Bezel while held
	RLColor control_border;    // Edge of a bezel, so light bezels show on light boxes
	RLColor field_bg;          // Text field background (textBackgroundColor)
	RLColor field_border;      // Text field edge
	RLColor track;             // Switch track when off, slider track, tab control track
	RLColor segment_selected;  // The raised segment of a tab control
	RLColor knob;              // Switch knob and slider thumb
	RLColor knob_edge;         // Faint outline so white knobs show on light rows
	RLColor menu_bg;           // Pop-up menu background
	RLColor menu_border;       // Pop-up menu edge
	RLColor shadow;            // Soft shadow under knobs, menus and alerts
	RLColor destructive;       // systemRed, for destructive buttons
	RLColor status_green;      // systemGreen, for the connection dot
	RLColor status_yellow;     // systemYellow, for "connecting"
}

const Palette DARK_PALETTE = {
	.window_bg        = { 30, 30, 32, 255 },
	.sidebar_bg       = { 44, 44, 46, 255 },
	.sidebar_border   = { 255, 255, 255, 22 },
	.group_bg         = { 40, 40, 42, 255 },
	.group_border     = { 255, 255, 255, 18 },
	.group_pressed    = { 56, 56, 58, 255 },
	.separator        = { 255, 255, 255, 26 },
	.label            = { 255, 255, 255, 217 },
	.secondary_label  = { 255, 255, 255, 140 },
	.tertiary_label   = { 255, 255, 255, 64 },
	.accent           = { 0, 145, 255, 255 },
	.on_accent        = { 255, 255, 255, 255 },
	.control_bg       = { 82, 82, 85, 255 },
	.control_pressed  = { 104, 104, 107, 255 },
	.control_border   = { 255, 255, 255, 14 },
	.field_bg         = { 28, 28, 30, 255 },
	.field_border     = { 255, 255, 255, 34 },
	.track            = { 66, 66, 69, 255 },
	.segment_selected = { 104, 104, 107, 255 },
	.knob             = { 255, 255, 255, 255 },
	.knob_edge        = { 0, 0, 0, 0 },
	.menu_bg          = { 46, 46, 48, 250 },
	.menu_border      = { 255, 255, 255, 30 },
	.shadow           = { 0, 0, 0, 90 },
	.destructive      = { 255, 66, 69, 255 },
	.status_green     = { 48, 209, 88, 255 },
	.status_yellow    = { 255, 214, 0, 255 },
};

const Palette LIGHT_PALETTE = {
	.window_bg        = { 250, 250, 250, 255 },
	.sidebar_bg       = { 236, 236, 238, 255 },
	.sidebar_border   = { 0, 0, 0, 16 },
	.group_bg         = { 242, 242, 243, 255 },
	.group_border     = { 0, 0, 0, 14 },
	.group_pressed    = { 226, 226, 228, 255 },
	.separator        = { 0, 0, 0, 26 },
	.label            = { 0, 0, 0, 217 },
	.secondary_label  = { 0, 0, 0, 128 },
	.tertiary_label   = { 0, 0, 0, 66 },
	.accent           = { 0, 136, 255, 255 },
	.on_accent        = { 255, 255, 255, 255 },
	.control_bg       = { 255, 255, 255, 255 },
	.control_pressed  = { 228, 228, 230, 255 },
	.control_border   = { 0, 0, 0, 36 },
	.field_bg         = { 255, 255, 255, 255 },
	.field_border     = { 0, 0, 0, 46 },
	.track            = { 218, 218, 221, 255 },
	.segment_selected = { 255, 255, 255, 255 },
	.knob             = { 255, 255, 255, 255 },
	.knob_edge        = { 0, 0, 0, 36 },
	.menu_bg          = { 248, 248, 248, 250 },
	.menu_border      = { 0, 0, 0, 30 },
	.shadow           = { 0, 0, 0, 40 },
	.destructive      = { 255, 56, 60, 255 },
	.status_green     = { 52, 199, 89, 255 },
	.status_yellow    = { 255, 204, 0, 255 },
};

// Text styles, after the macOS built-in text styles (HIG Typography). The
// macOS size is noted for each; the sizes actually used are in TEXT_SIZE.
enum TextStyle
{
	BODY,         // Body (13 pt): row labels, values, subtitles
	BODY_STRONG,  // Body emphasised (13 pt): strong body text
	CAPTION,      // Subheadline (11 pt): footers under form boxes, tick labels
	CONTROL,      // Body (13 pt): text inside controls
	TITLE,        // Large Title emphasised (26 pt): big numeric readouts
	HEADLINE,     // Headline (13 pt bold): section headers, alert titles
	TAGLINE,      // Light italic line under the sidebar logo
	PANE_TITLE,   // Title 3 emphasised (15 pt): the pane title in the title area
	ICON,         // Glyphs inside sidebar icons
}

const int TEXT_STYLE_COUNT = 9;  // Number of entries in TextStyle
// A point larger than macOS and a weight heavier (Medium for body text):
// raylib draws text without hinting, so the macOS sizes read thin and small
// on Linux screens.
const float[TEXT_STYLE_COUNT] TEXT_SIZE = { 14, 14, 12, 14, 26, 14, 12, 16, 11 };
const String[TEXT_STYLE_COUNT] TEXT_FONT_FILE = {
	"Inter-Medium.ttf", "Inter-SemiBold.ttf", "Inter-Medium.ttf",
	"Inter-Medium.ttf", "Inter-Bold.ttf", "Inter-Bold.ttf",
	"Inter-LightItalic.ttf", "Inter-Bold.ttf", "Inter-SemiBold.ttf",
};

// Layout metrics in points.
const float SIDEBAR_WIDTH   = 220;  // Includes the gap around the floating sidebar panel
const float SIDEBAR_GAP     = 8;    // Space between the sidebar panel and the window edges
const float SIDEBAR_RADIUS  = 14;   // Corner radius of the sidebar panel
const float SIDEBAR_ROW_H   = 28;   // Medium sidebar row
const float TITLE_BAR_H     = 52;   // Area at the top of the content holding the pane title
const float CONTENT_MARGIN  = 24;   // Space around the content column
const float CONTENT_MAX_W   = 600;  // Form boxes stop growing past this width
const float ROW_H           = 36;   // Standard form row height
const float ROW_INSET       = 12;   // Text inset inside a row, and the separator inset
const float GROUP_RADIUS    = 10;   // Corner radius of a form box
const float SECTION_GAP     = 22;   // Space between sections
const float CONTROL_H       = 24;   // Push buttons, pop-up buttons and tab controls
const float SWITCH_W        = 38;
const float SWITCH_H        = 22;
const float MENU_ITEM_H     = 22;   // Rows in a pop-up menu
const float MENU_PAD        = 5;    // Padding inside a pop-up menu

// Non-ASCII glyphs to rasterise: degree, middle dot, en dash, ellipsis, minus.
const int[] EXTRA_GLYPHS = { 0xB0, 0xB7, 0x2013, 0x2026, 0x2212 };

struct Theme
{
	Appearance appearance;
	Palette pal;
	RLFont[TEXT_STYLE_COUNT] fonts;
	RLTexture2D logo;     // White wordmark mask, tinted when drawn; id 0 if missing
}

Theme theme;

// Interface scale: logical points to physical pixels. Everything is laid out
// in points and drawn through a camera zoomed by this, and fonts and the logo
// are rasterised at this many pixels per point so they stay sharp.
float ui_scale = 1;

// The window size in points.
fn float screen_w() => rl::get_screen_width() / ui_scale;
fn float screen_h() => rl::get_screen_height() / ui_scale;

// Scissor rectangle given in points.
fn void begin_clip(float x, float y, float w, float h)
{
	rl::begin_scissor_mode((int)(x * ui_scale), (int)(y * ui_scale),
		(int)math::ceil(w * ui_scale), (int)math::ceil(h * ui_scale));
}

<*
 Load fonts and select the starting appearance.
 Fonts are rasterised at size * DPI scale so text stays crisp on HiDPI screens.
 @param font_dir : "Folder holding the Inter .ttf files, with trailing slash"
*>
fn void theme_init(String font_dir, Appearance appearance, float dpi_scale)
{
	set_appearance(appearance);
	load_fonts(font_dir, dpi_scale);
}

// (Re)load the fonts at `dpi_scale` pixels per point.
fn void load_fonts(String font_dir, float dpi_scale)
{
	foreach (f : theme.fonts) if (f.texture.id) rl::unload_font(f);
	// Printable ASCII plus the few typographic characters the UI uses.
	int[EXTRA_GLYPHS.len + 95] codepoints;
	for (int c = 0; c < 95; c++) codepoints[c] = 32 + c;
	foreach (i, g : EXTRA_GLYPHS) codepoints[95 + i] = g;

	@pool()
	{
		foreach (i, file : TEXT_FONT_FILE)
		{
			ZString path = string::tformat_zstr("%s%s", font_dir, file);
			int px = (int)(TEXT_SIZE[i] * dpi_scale + 0.5f);
			theme.fonts[i] = rl::load_font_ex(path, px, &codepoints, (int)codepoints.len);
			theme.fonts[i].texture.set_filter(BILINEAR);
		}
	};
}

fn void theme_shutdown()
{
	foreach (f : theme.fonts) rl::unload_font(f);
	if (theme.logo.id) rl::unload_texture(theme.logo);
	theme.logo = {};
}

<*
 Load the croaqd wordmark (resources/logo/croaqd_black.png) as a white mask,
 so draw_logo() can tint it with the palette's label colour in both
 appearances. The margins are cropped and the image is scaled once to the
 pixel height it's drawn at, which keeps it sharp without mipmaps.
 To swap in new artwork, replace the PNG: any dark-on-light or
 dark-on-transparent image works.
 @param path : "The logo PNG"
 @param height_px : "Drawn height in physical pixels (logical height * DPI scale)"
*>
fn void load_logo(String path, int height_px)
{
	@pool()
	{
		RLImage img = rl::load_image(path.zstr_tcopy());
		if (!img.data) return;
		rl::image_format(&img, UNCOMPRESSED_R8G8B8A8);
		RLColor* px = (RLColor*)img.data;
		for (int i = 0; i < img.width * img.height; i++)
		{
			RLColor c = px[i];
			int lum = (c.r * 299 + c.g * 587 + c.b * 114) / 1000;
			px[i] = { 255, 255, 255, (char)(c.a * (255 - lum) / 255) };
		}
		rl::image_alpha_crop(&img, 0.02f);
		if (img.height > 0 && height_px > 0)
		{
			int w = (int)((long)img.width * height_px / img.height);
			rl::image_resize(&img, w, height_px);
		}
		theme.logo = rl::load_texture_from_image(img);
		theme.logo.set_filter(BILINEAR);
		rl::unload_image(img);
	};
}

// High contrast: solid text, stronger edges and separators, and a deeper
// accent, on top of the dark or light palette.
bool high_contrast = false;

fn void set_appearance(Appearance appearance)
{
	theme.appearance = appearance;
	theme.pal = appearance == DARK ? DARK_PALETTE : LIGHT_PALETTE;
	if (!high_contrast) return;
	Palette* p = &theme.pal;
	if (appearance == DARK)
	{
		p.window_bg = { 0, 0, 0, 255 };
		p.sidebar_bg = { 22, 22, 24, 255 };
		p.group_bg = { 26, 26, 28, 255 };
		p.label = { 255, 255, 255, 255 };
		p.secondary_label = { 255, 255, 255, 225 };
		p.tertiary_label = { 255, 255, 255, 150 };
		p.accent = { 64, 170, 255, 255 };
		p.on_accent = { 0, 0, 0, 255 };   // White on this lighter blue is only about 2.5:1
		p.track = { 96, 96, 100, 255 };
		p.control_bg = { 70, 70, 74, 255 };
	}
	else
	{
		p.window_bg = { 255, 255, 255, 255 };
		p.sidebar_bg = { 232, 232, 235, 255 };
		p.group_bg = { 246, 246, 247, 255 };
		p.label = { 0, 0, 0, 255 };
		p.secondary_label = { 0, 0, 0, 215 };
		p.tertiary_label = { 0, 0, 0, 140 };
		p.accent = { 0, 92, 200, 255 };
		p.track = { 180, 180, 186, 255 };
	}
	char edge = appearance == DARK ? 255 : 0;
	p.separator = { edge, edge, edge, 100 };
	p.group_border = { edge, edge, edge, 110 };
	p.sidebar_border = { edge, edge, edge, 110 };
	p.control_border = { edge, edge, edge, 130 };
	p.field_border = { edge, edge, edge, 150 };
	p.menu_border = { edge, edge, edge, 130 };
	p.knob_edge = { 0, 0, 0, 120 };
}
