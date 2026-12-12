// common.c3: small layout helpers shared by several pages.
module croaqd;
import croaqd::ui, croaqd::model;

// A bold heading with a paragraph under it, outside any form box.
fn void info_block(String title, String body)
{
	ui::text(HEADLINE, title, ui::ctx.x + ui::ROW_INSET, ui::layout_y(), ui::theme.pal.label);
	ui::space(22);
	ui::note(body);
}

// Two footnote sentences joined with a space; either may be empty.
// Call inside @pool.
fn String join_notes(String a, String b)
{
	if (!a.len) return b;
	if (!b.len) return a;
	return string::tformat("%s %s", a, b);
}

// The "Restore Defaults" button at the end of a page.
// @return "true when pressed; the page then copies its fields from model::defaults()"
fn bool restore_defaults_button() => ui::button_bar({ "Restore Defaults" }) == 0;
