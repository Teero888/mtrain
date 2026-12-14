// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The setup of a run in song select's panel (D240): each hand's mode (D157), tempo, metronome, rubato, the bars to
 play (D241: "from bar" / "to bar" fields, Whole piece, Save as segment) on a sheet music preview, and the saved
 segments (D171). It works on the piece loaded on the play screen (play_load_score), so Play starts the run at once.

 The sheet preview (D245): dragging scrolls it (so does the wheel), right-dragging marks bars (D170), a right click
 clears them (D193), the marked range's edges can be dragged (D141); while marking or moving an edge, the mouse near
 or past the preview's left or right edge scrolls it that way (D249). A thin line shows where the preview plays.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::i18n, mtrain::play, mtrain::bind, mtrain::stats, mtrain::importer;
import std::math;

const String SETUP_FROM = "##setup-from";
const String SETUP_TO = "##setup-to";
const float EDGE_ZONE = 60;   // D249: px from the preview's edge where marking scrolls it
const float EDGE_SPEED = 30;  // staff spaces per second at the edge (twice that far past it)

fn void App.draw_song_setup(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	Theme saved = self.bar_theme();
	defer u.theme = saved;
	float row = u.theme.widget_h;
	float label_w = 90;
	// D316: each hand: its name with its colour dot, one connected switch of the modes (D157).
	foreach (hand : (Hand[2]){ RIGHT, LEFT })
	{
		u.begin_row(row);
		String name = i18n::tr(hand == RIGHT ? "play.right_hand" : "play.left_hand");
		gfx::Rect lr = u.next_rect(label_w, row);
		self.r.circle(lr.x + 6, lr.y + row / 2, 5, hand_colour(u, hand));
		u.text_in(u.font, name, { lr.x + 18, lr.y, lr.w - 18, lr.h }, u.theme.text_size, u.theme.text, 0);
		HandMode m = p.hands[hand.ordinal];
		if (self.segmented(hand == RIGHT ? "##rh" : "##lh", &m, math::min(u.layout().area.right() - u.layout().x, 440.0f))) self.play_set_hand(hand, m);
		u.end_row();
	}
	// Tempo: the slider with its value, and quick picks; a Wait run is always at 100 % (D266).
	u.begin_row(row);
	if (self.setup_waits())
	{
		gfx::Rect lr = u.next_rect(0, row);
		u.text_in(u.font, i18n::tr("play.tempo_wait"), { lr.x + 18, lr.y, lr.w - 18, lr.h }, u.theme.text_size, u.theme.text_dim, 0);
	}
	else
	{
		gfx::Rect lr = u.next_rect(label_w, row);
		u.text_in(u.font, i18n::tr("play.tempo"), { lr.x + 18, lr.y, lr.w - 18, lr.h }, u.theme.text_size, u.theme.text, 0);
		float picks_w = 3 * 64 + 3 * u.theme.spacing;
		Layout* l = u.layout();
		u.push_layout({ l.x, l.y, math::max(140.0f, l.area.right() - l.x - picks_w), row });
		float tempo = p.tempo_pct;
		if (u.slider("##tempo", &tempo, 20, 200, "%.0f %%", 5)) self.play_set_tempo(tempo);
		u.pop_layout();
		foreach (pct : (float[3]){ 50, 75, 100 })
		{
			if (u.button(string::tformat("%.0f %%##tempo-%.0f", pct, pct), 64, false)) self.play_set_tempo(pct);
		}
	}
	u.end_row();
	u.begin_row(row);
	u.space(10); // the labels line up with the hands' and the tempo's
	bool metro = p.metronome;
	if (u.toggle(i18n::tr("play.metronome"), &metro, 200)) self.play_set_metronome(metro);
	u.space(16);
	bool rubato = p.rubato;
	if (u.toggle(i18n::tr("play.rubato"), &rubato, 170)) self.play_set_rubato(rubato);
	u.end_row();
	if (p.score.has_instruments()) self.draw_parts_row(row, label_w);
	u.space(4);
	// D316: what to play: the whole piece, a saved segment or + (the bars selected) as tabs above the sheet.
	self.draw_segment_tabs(row);
	float play_h = math::round(saved.widget_h * 1.15f);
	float rest = u.layout().area.bottom() - u.layout().y - play_h - u.theme.spacing;
	gfx::Rect sheet = u.next_rect(0, math::max(70.0f, rest));
	self.draw_sheet_preview(sheet);
	self.draw_range_label(sheet, row);
	self.draw_preview_button(sheet, row);
	// Play, always at the bottom right, saying what it plays.
	String what = p.segment >= 0 ? p.segments[p.segment].name : p.seg_a >= 0 ? self.bars_label(p.seg_a, p.seg_b) : "";
	String label = what.len ? string::tformat(i18n::tr("songs.play_what"), what) : i18n::tr("songs.play");
	u.theme = saved;
	float bw = math::max(220.0f, self.fonts.semibold.measure(label, u.theme.text_size) + 80);
	u.begin_row(play_h);
	u.space(math::max(0.0f, u.layout().area.w - bw));
	Theme t = u.theme;
	u.theme.widget_h = play_h;
	if (u.button(string::tformat("▶  %s##play", label), bw, true)) self.songs_play();
	u.theme = t;
	u.end_row();
	if (ss.seg_menu >= 0) self.draw_segment_menu();
}

<* D365: a part's name: its General MIDI instrument (the track names of such files are often something else). *>
fn String part_label(Part* p) => p.drums() ? i18n::tr("songs.drums") : score::gm_name(p.program);

<* D365: the instruments of a piece with more than one: the ones played, and a button that shows them all in the sheet's place. *>
fn void App.draw_parts_row(&self, float row, float label_w)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	u.begin_row(row);
	String name = i18n::tr("songs.parts");
	gfx::Rect lr = u.next_rect(math::max(label_w, u.font.measure(name, u.theme.text_size) + 18 + 12), row);
	u.text_in(u.font, name, { lr.x + 18, lr.y, lr.w - 18, lr.h }, u.theme.text_size, u.theme.text, 0);
	// The instruments played (each name once), and how many there are; just the counts when the names don't fit.
	Part[] parts = p.score.parts.array_view();
	PartMode[] modes = self.shown_part_modes();
	DString played;
	played.tinit();
	int n_played = 0;
	foreach (i, &pt : parts)
	{
		if (modes[i] != PLAY) continue;
		n_played++;
		String inst = part_label(pt);
		bool seen = false;
		foreach (k, &q : parts[:i]) if (modes[k] == PLAY && part_label(q) == inst) seen = true;
		if (seen) continue;
		if (played.len()) played.append(", ");
		played.append(inst);
	}
	String count = string::tformat(i18n::tr("songs.parts_count"), parts.len);
	String label = string::tformat("%s  ·  %s  ▾##parts-open", played.str_view(), count);
	float room = u.layout().area.right() - u.layout().x;
	if (u.button_width(label) > room) label = string::tformat("%s  ▾##parts-open", string::tformat(i18n::tr("songs.parts_played"), n_played, parts.len));
	if (u.button(label, math::min(u.button_width(label), room), ss.parts_open)) ss.parts_open = !ss.parts_open;
	u.end_row();
}

<*
 D365: the instruments panel, over the list of pieces (the sheet stays in view and follows the changes): every
 instrument with what it does, Play (on the sheet, for you), Listen (played along) or Muted; a drum part only Listen or
 Muted when there is anything else. A click outside it or Esc closes it.
*>
fn void App.draw_parts_panel(&self, gfx::Rect area)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	Part[] parts = p.score.parts.array_view();
	PartMode[] modes = self.shown_part_modes();
	float row = u.theme.widget_h;
	float head = 44;
	float list_h = parts.len * (row + u.theme.spacing) + 16;
	gfx::Rect box = { area.x, area.y, area.w, math::min(area.h, u.theme.padding * 2 + head + list_h) };
	if ((u.in.pressed || u.in.right_pressed) && !u.mouse_over(box))
	{
		ss.parts_open = false;
		return;
	}
	self.r.rounded_rect(box, u.theme.radius + 4, u.theme.bg_bottom); // the list of pieces doesn't show through
	u.begin_panel(box, i18n::tr("songs.parts"));
	// ✕ on the top right.
	gfx::Rect close = { box.right() - u.theme.padding - 32, box.y + u.theme.padding, 32, 32 };
	ulong close_id = u.id("##parts-close");
	bool closing = u.clickable(close_id, close, i18n::tr("songs.cancel"));
	float hover = u.animate(close_id, u.mouse_over(close) ? 1 : 0);
	self.r.circle(close.x + 16, close.y + 16, 16, u.theme.panel_hover.mix(u.theme.accent, 0.3f * hover));
	u.text_in(u.font, "✕", close, u.theme.text_size, u.theme.text, 0.5f);
	Layout* l = u.layout();
	gfx::Rect list = { l.area.x, l.y, l.area.w, math::max(row, box.bottom() - u.theme.padding - l.y) };
	u.begin_scroll("##parts-list", list);
	float switch_w = math::min(300.0f, u.layout().area.w * 0.55f);
	int change = -1;
	PartMode to;
	foreach (i, &pt : parts)
	{
		u.begin_row(row);
		float name_w = math::max(80.0f, u.layout().area.w - switch_w - 24);
		gfx::Rect r = u.next_rect(name_w, row);
		String name = part_label(pt);
		float nw = u.font_semibold.measure(name, u.theme.text_size);
		u.text_in(u.font_semibold, name, r, u.theme.text_size, modes[i] == MUTED ? u.theme.text_dim : u.theme.text, 0);
		// How many notes, and the track's name, as far as they fit.
		float info_size = u.theme.text_size * 0.8f;
		float room = r.w - nw - 12;
		String info = string::tformat(i18n::tr("songs.part_notes"), pt.notes);
		String named = pt.name.len ? string::tformat("%s  ·  %s", info, pt.name) : info;
		if (u.font.measure(named, info_size) <= room) info = named;
		if (u.font.measure(info, info_size) <= room)
		{
			u.text_in(u.font, info, { r.x + nw + 10, r.y, room, r.h }, info_size, u.theme.text_dim, 0);
		}
		bool playable = importer::part_playable(parts, i);
		PartMode[3] all = { PLAY, LISTEN, MUTED };
		PartMode[] shown = playable ? all[..] : all[1..];
		String[3] labels;
		int sel = 0;
		foreach (k, m : shown)
		{
			labels[k] = hand_mode_label(m == PLAY ? HandMode.PLAY : m == LISTEN ? HandMode.LISTEN : HandMode.MUTED);
			if (m == modes[i]) sel = (int)k;
		}
		if (self.switch_row(string::tformat("##part-%d", i), labels[:shown.len], &sel, switch_w))
		{
			change = (int)i;
			to = shown[sel];
		}
		u.end_row();
	}
	u.end_scroll(list);
	u.end_panel();
	if (closing) ss.parts_open = false;
	if (change >= 0) self.play_set_part(change, to);
}

<* D316: one connected switch of the hand modes; true when another was picked. *>
fn bool App.segmented(&self, String id_base, HandMode* m, float w)
{
	String[HandMode::values.len] labels;
	foreach (i, mode : HandMode::values) labels[i] = hand_mode_label(mode);
	int sel = m.ordinal;
	if (!self.switch_row(id_base, &labels, &sel, w)) return false;
	*m = HandMode::values[sel];
	return true;
}

<* One connected switch of choices (D316, D321), w wide (0: the rest of the row); true when another was picked. *>
fn bool App.switch_row(&self, String id_base, String[] labels, int* sel, float w = 0)
{
	Ui* u = &self.ui;
	float row = u.theme.widget_h;
	gfx::Rect r = u.next_rect(w, row);
	self.r.rounded_rect(r, row / 2, u.theme.panel_hover);
	// Each cell as wide as its label, the room left shared out evenly (squeezed alike when short of room).
	float pad = 24;
	float sum = 0;
	foreach (text : labels) sum += u.font_semibold.measure(text, u.theme.text_size) + pad;
	float extra = (r.w - sum) / labels.len;
	float squeeze = sum > r.w ? r.w / sum : 1;
	float cx = r.x;
	bool changed = false;
	foreach (i, text : labels)
	{
		float tw = u.font_semibold.measure(text, u.theme.text_size) + pad;
		float sw = squeeze < 1 ? tw * squeeze : tw + extra;
		gfx::Rect cell = { cx, r.y, sw, row };
		cx += sw;
		ulong id = u.id(string::tformat("%s%s-%d", text, id_base, i));
		bool clicked = u.clickable(id, cell, text);
		float hover = u.animate(id, u.mouse_over(cell) ? 1 : 0);
		bool on = *sel == i;
		if (on)
		{
			self.r.rounded_rect(cell.shrink(3), (row - 6) / 2, u.theme.accent);
		}
		else if (hover > 0.01f)
		{
			self.r.rounded_rect(cell.shrink(3), (row - 6) / 2, u.theme.accent.with_alpha(0.2f * hover));
		}
		u.text_in(u.font_semibold, text, cell, u.theme.text_size, on ? u.theme.text : u.theme.text_dim, 0.5f);
		u.nav_ring(id, cell.shrink(2), (row - 4) / 2);
		if (clicked && !on)
		{
			*sel = (int)i;
			changed = true;
		}
	}
	return changed;
}

<* D316: Whole piece, the saved segments (numbered like their keys, 1-9; right-click: Rename, Delete) and + (save the bars selected). *>
fn void App.draw_segment_tabs(&self, float row)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	u.begin_row(row);
	if (u.button(string::tformat("%s##seg-whole", i18n::tr("play.whole_piece")), 0, p.seg_a < 0))
	{
		self.play_clear_bars();
		self.setup_reveal_bars();
	}
	if (ss.seg_renaming && p.segment < 0) ss.seg_renaming = false;
	foreach (i, &sg : p.segments)
	{
		if (ss.seg_renaming && p.segment == (int)i)
		{
			Layout* l = u.layout();
			u.push_layout({ l.x, l.y, 200, row }); // the row moves on past it when popped
			bool submitted;
			u.text_input(SEG_NAME_FIELD, &p.seg_name, i18n::tr("play.segment_name"), &submitted);
			u.pop_layout();
			if (submitted)
			{
				self.segment_rename_done();
			}
			else if (u.focus != u.id(SEG_NAME_FIELD) && u.pending_focus != u.id(SEG_NAME_FIELD))
			{
				ss.seg_renaming = false;
			}
			continue;
		}
		String label = string::tformat("%d · %s##segment-%d", i + 1, sg.name, i);
		Layout* l = u.layout();
		float bw = u.button_width(label);
		gfx::Rect r = { l.x, l.y, bw, row };
		if (u.button(label, bw, p.segment == (int)i)) self.play_activate_segment((int)i);
		if (u.in.right_pressed && u.mouse_over(r))
		{
			ss.seg_menu = (int)i;
			ss.seg_menu_x = u.in.mx;
			ss.seg_menu_y = u.in.my;
		}
	}
	if (p.seg_a >= 0 && p.segment < 0 && u.button("+##seg-save", row * 1.4f)) self.play_save_segment();
	u.end_row();
}

const String SEG_NAME_FIELD = "##segment-name";

fn void App.segment_rename_done(&self)
{
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	ss.seg_renaming = false;
	self.ui.focus = 0;
	if (p.segment < 0) return;
	Segment* sg = &p.segments[p.segment];
	String name = p.seg_name.str_view().trim();
	if (!name.len) return;
	free(sg.name);
	sg.name = name.copy(mem);
	self.play_save_options();
}

<* A segment's right-click menu: Rename (its chip becomes a field), Delete. *>
fn void App.draw_segment_menu(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	if (ss.seg_menu >= (int)p.segments.len())
	{
		ss.seg_menu = -1;
		return;
	}
	float w = 200;
	float pad = 8;
	float row = u.theme.widget_h;
	gfx::Rect box = { math::min(ss.seg_menu_x, self.r.view_w - w - 8), ss.seg_menu_y, w, pad * 2 + row * 2 + u.theme.spacing };
	if ((u.in.pressed || u.in.right_pressed) && !u.mouse_over(box))
	{
		ss.seg_menu = -1;
		return;
	}
	self.r.rounded_rect({ box.x - 1, box.y - 1, box.w + 2, box.h + 2 }, u.theme.radius + 1, u.theme.border);
	self.r.rounded_rect(box, u.theme.radius, u.theme.panel_hover.with_alpha(1));
	u.push_layout(box.shrink(pad));
	int i = ss.seg_menu;
	if (self.menu_row(string::tformat("%s##seg-rename", i18n::tr("profiles.rename")), false))
	{
		ss.seg_menu = -1;
		self.play_activate_segment(i);
		ss.seg_renaming = true;
		u.focus_text(SEG_NAME_FIELD, true);
	}
	if (self.menu_row(string::tformat("%s##seg-delete", i18n::tr("play.delete_segment")), false))
	{
		ss.seg_menu = -1;
		self.play_activate_segment(i);
		self.play_delete_segment();
		self.play_clear_bars();
	}
	u.pop_layout();
}

<* D318: on the sheet's top left, a small round button: pause the preview / play it. *>
fn void App.draw_preview_button(&self, gfx::Rect sheet, float row)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	float d = row * 0.9f;
	gfx::Rect r = { sheet.x + 8, sheet.y + 8, d, d };
	ss.on_sheet[0] = r;
	String label = ss.preview_paused ? "##preview-play" : "##preview-pause";
	ulong id = u.id(label);
	bool clicked = u.clickable(id, r, i18n::tr(ss.preview_paused ? "songs.preview_play" : "songs.preview_pause"));
	float hover = u.animate(id, u.mouse_over(r) ? 1 : 0);
	float cx = r.x + d / 2;
	float cy = r.y + d / 2;
	self.r.circle(cx, cy, d / 2, u.theme.panel_hover.mix(u.theme.accent, 0.3f * hover).with_alpha(0.95f));
	if (ss.preview_paused)
	{
		u.text_in(u.font, "▶", { r.x + 1, r.y, d, d }, d * 0.45f, u.theme.text, 0.5f);
	}
	else
	{
		float bw = d * 0.12f;
		float bh = d * 0.38f;
		self.r.rounded_rect({ cx - bw * 1.6f, cy - bh / 2, bw, bh }, bw / 2, u.theme.text);
		self.r.rounded_rect({ cx + bw * 0.6f, cy - bh / 2, bw, bh }, bw / 2, u.theme.text);
	}
	u.nav_ring(id, r, d / 2);
	if (clicked) self.songs_toggle_preview();
}

<*
 D316: on the sheet's top right, what is selected: "Whole piece" or the bars (✕ clears them); a click on it types
 the bars instead (from / to fields, D241).
*>
fn void App.draw_range_label(&self, gfx::Rect sheet, float row)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	float h = row * 0.9f;
	float y = sheet.y + 8;
	ulong from_id = u.id(SETUP_FROM);
	ulong to_id = u.id(SETUP_TO);
	if (ss.range_edit)
	{
		// The fields, until neither has the focus.
		String fl = i18n::tr("play.from_bar");
		String tl = i18n::tr("play.to_bar");
		float pad = 12;
		// What setup_bar_field lays out: each label (+2) and its 76 px field, with the row's spacing between them.
		float inner = self.fonts.regular.measure(fl, u.theme.text_size) + 2 + self.fonts.regular.measure(tl, u.theme.text_size) + 2
		              + 76 * 2 + u.theme.spacing * 3;
		float w = inner + pad * 2;
		gfx::Rect box = { sheet.right() - w - 8, y - 4, w, h + 8 };
		ss.on_sheet[1] = box;
		self.r.rounded_rect(box, (h + 8) / 2, u.theme.panel_hover.with_alpha(1));
		u.push_layout({ box.x + pad, box.y + 4, inner, h }, true);
		u.layout().row_h = h;
		Theme t = u.theme;
		u.theme.widget_h = h;
		self.setup_bar_field(SETUP_FROM, &p.from_text, fl, h);
		self.setup_bar_field(SETUP_TO, &p.to_text, tl, h);
		u.theme = t;
		u.pop_layout();
		if (u.focus != from_id && u.focus != to_id && u.pending_focus != from_id) ss.range_edit = false;
		return;
	}
	String text = p.seg_a >= 0 ? self.bars_label(p.seg_a, p.seg_b) : i18n::tr("play.type_bars");
	float tw = self.fonts.regular.measure(text, u.theme.text_size);
	float clear_w = p.seg_a >= 0 ? h - 6 : 0;
	gfx::Rect pill = { sheet.right() - 8 - (tw + 28 + clear_w), y, tw + 28 + clear_w, h };
	gfx::Rect label_r = { pill.x, pill.y, tw + 28, h };
	ss.on_sheet[1] = pill;
	ulong id = u.id("##range-label");
	bool clicked = u.clickable(id, label_r, text);
	float hover = u.animate(id, u.mouse_over(label_r) ? 1 : 0);
	self.r.rounded_rect(pill, h / 2, u.theme.panel_hover.mix(u.theme.accent, 0.25f * hover).with_alpha(0.95f));
	u.text_in(u.font, text, label_r, u.theme.text_size, u.theme.text, 0.5f);
	u.nav_ring(id, label_r, h / 2);
	if (clicked)
	{
		ss.range_edit = true;
		u.focus_text(SETUP_FROM, true);
	}
	if (p.seg_a >= 0)
	{
		// The ✕ in a circle as high as the pill less 6 px, 3 px in from its right end.
		gfx::Rect x = { pill.right() - h + 3, pill.y + 3, h - 6, h - 6 };
		if (self.icon_button("✕##range-clear", x, false, h * 0.5f))
		{
			self.play_clear_bars();
			self.setup_reveal_bars();
		}
	}
}

<* A small "from bar" / "to bar" field (written bar numbers); the bars change as soon as both fit. *>
fn void App.setup_bar_field(&self, String id, DString* text, String label, float row)
{
	Ui* u = &self.ui;
	gfx::Rect lr = u.next_rect(self.fonts.regular.measure(label, u.theme.text_size) + 2, row);
	u.text_in(u.font, label, lr, u.theme.text_size, u.theme.text_dim, 0);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, 76, row }); // the row moves on past it when popped
	if (u.text_input(id, text, "", null)) self.setup_apply_fields();
	u.pop_layout();
}

<* The first bar (in playing order, from `from` on) with the written number num; -1 if none. *>
fn int App.bar_numbered(&self, String num, int from)
{
	PlayScreen* p = &self.play_screen;
	num = num.trim();
	if (!num.len) return -1;
	for (int k = math::max(from, 0); k < (int)p.tl.bars.len(); k++)
	{
		if (p.score.measures[p.tl.bars[k].measure].number == num) return k;
	}
	return -1;
}

<*
 D241: the fields typed: from the first bar with that number, to the first one with the "to" number at or after it
 (a repeat's second time is picked on the sheet); one field empty means from the start or to the end, both empty the
 whole piece. Something that doesn't fit changes nothing.
*>
fn void App.setup_apply_fields(&self)
{
	PlayScreen* p = &self.play_screen;
	String f = p.from_text.str_view().trim();
	String t = p.to_text.str_view().trim();
	int n = (int)p.tl.bars.len();
	if (n == 0) return;
	if (!f.len && !t.len)
	{
		self.play_clear_bars();
		self.setup_reveal_bars();
		return;
	}
	int a = f.len ? self.bar_numbered(f, 0) : 0;
	if (a < 0) return;
	int b = t.len ? self.bar_numbered(t, a) : n - 1;
	if (b < 0) return;
	self.play_set_bars(a, b);
	self.setup_reveal_bars();
}

<* The marked bars changed: the fields show them (unless being typed in), the preview plays them (D247). *>
fn void App.setup_marks_changed(&self)
{
	PlayScreen* p = &self.play_screen;
	Ui* u = &self.ui;
	if (u.focus != u.id(SETUP_FROM))
	{
		p.from_text.clear();
		if (p.seg_a >= 0) p.from_text.append(p.score.measures[p.tl.bars[p.seg_a].measure].number);
	}
	if (u.focus != u.id(SETUP_TO))
	{
		p.to_text.clear();
		if (p.seg_b >= 0) p.to_text.append(p.score.measures[p.tl.bars[p.seg_b].measure].number);
	}
	if (self.screen == SONGS) self.songs_restart_preview();
}

<* The preview shows the start of the bars to play (or of the piece). *>
fn void App.setup_reveal_bars(&self)
{
	PlayScreen* p = &self.play_screen;
	p.preview_x = p.seg_a >= 0 && p.seg_a < (int)p.eng.measures.len() ? math::max(self.bar_left(p.seg_a) - 3, 0.0f) : 0;
	self.setup_marks_changed();
}

<* The bar (in playing order) at engraving x. *>
fn int App.bar_at_x(&self, float x)
{
	PlayScreen* p = &self.play_screen;
	int b = 0;
	foreach (i, &m : p.eng.measures) if (m.x <= x) b = (int)i;
	return math::clamp(b, 0, math::max((int)p.tl.bars.len() - 1, 0));
}

<* The song second at engraving x: the playback tick between the engraving's columns around it. *>
fn double App.sec_at_x(&self, float x)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	sz n = e.columns.len();
	if (n == 0) return 0;
	long tick = e.columns[n - 1].play_tick;
	if (x <= e.columns[0].x)
	{
		tick = e.columns[0].play_tick;
	}
	else
	{
		for (sz i = 1; i < n; i++)
		{
			if (e.columns[i].x < x) continue;
			Column c0 = e.columns[i - 1];
			Column c1 = e.columns[i];
			float f = c1.x > c0.x ? (x - c0.x) / (c1.x - c0.x) : 0;
			tick = c0.play_tick + (long)((float)(c1.play_tick - c0.play_tick) * f);
			break;
		}
	}
	return p.tl.sec_at(tick);
}

<* The bar in the middle of the sheet preview (for the D86 keys in song select). *>
fn int App.setup_view_bar(&self) => self.bar_at_x(self.play_screen.preview_x + self.play_screen.preview_w / 2);

<* D241, D245: the engraved sheet, scrollable; right-drag marks the bars to play. *>
fn void App.draw_sheet_preview(&self, gfx::Rect r)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	if (e.measures.len() == 0) return;
	float sp = math::clamp(r.h / (e.bottom - e.top + 1.5f), 2.0f, 9.0f);
	float oy = r.y + r.h / 2 - (e.top + e.bottom) / 2 * sp;
	p.preview_w = r.w / sp;
	float max_x = math::max(e.width - p.preview_w + 1, 0.0f);
	bool over = u.mouse_over(r);
	if (over && u.in.scroll != 0)
	{
		p.preview_x -= u.in.scroll * 6;
		p.preview_manual = true;
	}
	// D249: marking bars or moving the range's edges near (or past) an edge scrolls that way, faster further out.
	if (p.marking || p.edge_drag != 0)
	{
		float zone = math::min(EDGE_ZONE, r.w / 4);
		float k = 0;
		if (u.in.mx < r.x + zone) k = -math::min((r.x + zone - u.in.mx) / zone, 2.0f);
		if (u.in.mx > r.right() - zone) k = math::min((u.in.mx - (r.right() - zone)) / zone, 2.0f);
		p.preview_x += k * EDGE_SPEED * u.dt;
	}
	// D317: while the preview plays (and it wasn't moved by hand), the sheet glides along so its line stays in view:
	// once the line leaves the middle 10-90 %, it goes back to a quarter from the left.
	SongSelect* ss = &self.songs;
	if (!p.preview_manual && !p.marking && p.edge_drag == 0 && ss.has_session && ss.ses.state == RUNNING)
	{
		float line = e.playhead_x(math::max(ss.ses.tick_pos(), 0.0));
		if (line < p.preview_x + p.preview_w * 0.1f || line > p.preview_x + p.preview_w * 0.9f || p.preview_follow)
		{
			p.preview_follow = true;
			float target = line - p.preview_w * 0.25f;
			p.preview_x += (target - p.preview_x) * (1 - math::exp(-6 * u.dt));
			if (math::abs(target - p.preview_x) < 0.5f) p.preview_follow = false;
		}
	}
	p.preview_x = math::clamp(p.preview_x, -1.0f, max_x);
	float ox = r.x - p.preview_x * sp;
	// Marking (right-drag, D170) and the range's edges (D141) first; otherwise a drag scrolls.
	bool on_button = u.mouse_over(self.songs.on_sheet[0]) || u.mouse_over(self.songs.on_sheet[1]);
	bool took = on_button || (!p.preview_drag && self.play_mark_mouse(r, r.y, ox, sp));
	if (!took && over && u.in.pressed)
	{
		p.preview_drag = true;
		p.preview_moved = false;
		p.preview_manual = true;
		p.preview_drag_mx = u.in.mx;
		p.preview_drag_x = p.preview_x;
	}
	if (p.preview_drag)
	{
		float moved = u.in.mx - p.preview_drag_mx;
		if (math::abs(moved) > 4) p.preview_moved = true;
		p.preview_x = math::clamp(p.preview_drag_x - (p.preview_moved ? moved : 0) / sp, -1.0f, max_x);
		if (!u.in.down)
		{
			p.preview_drag = false;
			// D319: a click without moving: the preview plays from there (and the sheet follows it again).
			if (!p.preview_moved)
			{
				p.preview_manual = false;
				self.songs_seek_preview(self.sec_at_x(p.preview_x + (u.in.mx - r.x) / sp - engrave::head_middle()));
			}
		}
		ox = r.x - p.preview_x * sp;
	}
	Color ink = u.theme.text;
	if (self.settings.sheet_paper)
	{
		self.r.rounded_rect(r, 10, u.theme.paper);
		ink = u.theme.paper_ink;
	}
	else
	{
		self.r.rounded_rect(r, 10, u.theme.well);
	}
	self.r.push_clip(r);
	self.draw_marked_bars(ox, oy, sp);
	Color[5] inks = { ink, ink, ink, ink, ink };
	draw_engraving_inks(&self.r, &self.fonts, e, ox, oy, sp, (r.x - ox) / sp, (r.right() - ox) / sp, inks);
	// Where the preview plays; paused, where it goes on from.
	bool playing = ss.has_session && ss.ses.state == RUNNING;
	if (playing || ss.preview_paused)
	{
		double sec = playing ? ss.ses.pos : self.songs_preview_from(ss.paused_pos);
		float px = ox + e.playhead_x(math::max(p.tl.tick_pos_at(math::max(sec, 0.0)), 0.0)) * sp;
		self.r.rect({ px - 1, oy + (e.top - 0.5f) * sp, 2, (e.bottom - e.top + 1) * sp }, u.theme.accent.with_alpha(0.6f));
	}
	self.r.pop_clip();
	if (p.seg_a < 0 && !p.marking)
	{
		u.text_in(&self.fonts.regular, i18n::tr("play.mark_hint"), { r.x + 12, r.bottom() - 26, r.w - 24, 20 }, 13,
		          u.theme.text_dim, 0);
	}
}

<* D70/D86 actions in song select (bound to MIDI, as the search field takes the keys): the setup of the selected piece. *>
fn void App.songs_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	if (!self.songs_loaded()) return;
	switch (a)
	{
		case PLAY_PAUSE: self.songs_play();
		case TEMPO_UP: if (!self.setup_waits()) self.play_set_tempo(p.tempo_pct + 5);
		case TEMPO_DOWN: if (!self.setup_waits()) self.play_set_tempo(p.tempo_pct - 5);
		case METRONOME_TOGGLE: self.play_set_metronome(!p.metronome);
		case CYCLE_HANDS:
			// D86: left alone -> right alone -> both (the other hand played for you, D68).
			HandMode r = p.hands[Hand.RIGHT.ordinal];
			HandMode l = p.hands[Hand.LEFT.ordinal];
			if (l == WAIT && r != WAIT)
			{
				self.play_set_hand(RIGHT, WAIT);
				self.play_set_hand(LEFT, LISTEN);
			}
			else if (r == WAIT && l != WAIT)
			{
				self.play_set_hand(LEFT, WAIT);
			}
			else
			{
				self.play_set_hand(LEFT, WAIT);
				self.play_set_hand(RIGHT, LISTEN);
			}
		default:
			self.play_practice_action(a);
	}
}

<* "under a minute", "12 min", "2 h 8 min". *>
fn String played_time(double secs)
{
	int min = (int)(secs / 60);
	if (min < 1) return i18n::tr("songs.time_short");
	if (min < 60) return string::tformat(i18n::tr("songs.time_minutes"), min);
	return string::tformat(i18n::tr("songs.time_hours"), min / 60, min % 60);
}

<*
 D316 (D259, D276): three tiles: time played on the piece, its tries and finished runs, the last grades (and the best
 of the setup as it is now). A click on them opens the piece's history (D260).
*>
fn void App.draw_song_stats(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Totals piece = self.history.totals(p.hash);
	RunRecord key = self.setup_key();
	RunRecord* best = key.kind.len ? self.history.best(&key) : null;
	RunRecord*[] mine = self.history.of_piece(p.hash);
	float h = 50;
	gfx::Rect row = u.next_rect(0, h);
	float gap = u.theme.spacing;
	float w = (row.w - gap * 2) / 3;
	ulong id = u.id("##stats");
	bool clicked = u.clickable(id, row, i18n::tr("history.open"));
	float hover = u.animate(id, u.mouse_over(row) ? 1 : 0);
	for (int i = 0; i < 3; i++)
	{
		gfx::Rect t = { row.x + (w + gap) * i, row.y, w, h };
		self.r.rounded_rect(t, 14, u.theme.panel_hover.mix(u.theme.accent, 0.12f * hover).with_alpha(0.7f));
		gfx::Rect big = { t.x + 14, t.y + 3, t.w - 28, 26 };
		gfx::Rect small = { t.x + 14, t.y + 28, t.w - 28, 18 };
		switch (i)
		{
			case 0:
				u.text_in(&self.fonts.bold, piece.seconds > 0 ? played_time(piece.seconds) : "–", big, 20, piece.seconds > 0 ? u.theme.text : u.theme.text_dim);
				u.text_in(u.font, i18n::tr("songs.stat_played"), small, 13, u.theme.text_dim);
			case 1:
				u.text_in(&self.fonts.bold, string::tformat(i18n::tr(piece.attempts == 1 ? "songs.stat_tries_one" : "songs.stat_tries"), piece.attempts), big, 18, u.theme.text);
				u.text_in(u.font, string::tformat(i18n::tr("songs.stat_finished"), piece.finished), small, 13, u.theme.text_dim);
			default:
				if (mine.len == 0)
				{
					u.text_in(&self.fonts.bold, "–", big, 18, u.theme.text_dim);
				}
				else
				{
					float x = big.x;
					foreach (r : mine[:math::min(mine.len, (sz)3)])
					{
						u.text_in(&self.fonts.bold, r.grade, { x, big.y, 40, big.h }, 20, self.grade_colour(grade_from(r.grade)));
						x += self.fonts.bold.measure(r.grade, 20) + 12;
					}
				}
				String sub = best ? string::tformat(i18n::tr("songs.stat_best"), best.grade, best.accuracy) : i18n::tr("songs.stat_last");
				u.text_in(u.font, sub, small, 13, u.theme.text_dim);
		}
	}
	u.nav_ring(id, row, 14);
	if (clicked) self.history_open(SONGS);
}
