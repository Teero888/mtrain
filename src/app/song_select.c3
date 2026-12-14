// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Song select (D80, D122, D175-D177): an osu!-style carousel of the library on the right, grouped by composer like
 osu!'s beatmap sets (D289): a card per composer, opened and closed by the player (D293), a Favourites group first
 (D290); search, sort by title or last played (D291). The selected piece on the left in a panel half the screen wide (D244): what it is, Play
 and Remove (with a confirm), and its setup for the run (D240, song_setup.c3: hands, tempo, metronome, rubato, the
 bars to play on a sheet music preview, saved segments). The selected piece is loaded in the background like the
 file browser's preview, into the play screen's state (so Play starts at once), and plays as a preview at the
 volume Listen has (D286): the marked bars, or from the start (D247).

 Keys (the search field always takes letters, so the screen handles its own keys like the file browser, D102):
 up / down (and Ctrl+P / Ctrl+N) move over the cards, groups' and pieces' (D293), Page Up / Page Down jump a group;
 nav right (Right, Ctrl+F) opens or closes the cursor's group (from one of its pieces: closes it), so does Enter on a
 group's card; nav left (Left, Ctrl+B) goes to the panel, where the menu directions navigate as on other screens;
 on a piece Enter plays; Ctrl+D marks a favourite, Delete (with an empty search) removes, Space (with an empty search)
 pauses and plays the preview (D402), Esc clears the search or goes back to the main menu.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::library, mtrain::score, mtrain::i18n, mtrain::play, mtrain::audio, mtrain::store, mtrain::store::paths, mtrain::stats;
import std::io, std::math, std::sort, std::time, std::collections::list;

const String SONGS_SEARCH = "##songs-search";
const String SONGS_LIST = "##songs-list";
const double PREVIEW_DELAY = 0.35;  // a selection must stay this long before its preview loads
const float CARD_H = 72;   // a piece's card
const float GROUP_H = 50;  // D294: a group's card, lower and flat
const float CARD_GAP = 10;
const float PIECE_INDENT = 34; // pieces sit to the right of their group's card
const float WHEEL_CARDS = 1.5f; // D340: cards the view moves per wheel notch

<* D291: grouped by composer, the sort orders the groups and the pieces in them. *>
enum SongSort : char (String key)
{
	TITLE { "songs.sort_title" },
	LAST_PLAYED { "songs.sort_last_played" },
}

<* The sort's name in the config ([songs] sort): the key after "songs.sort_". *>
fn String SongSort.config_name(self) => self.key[11..];

<* D289: a group of the carousel: a composer's pieces, or the favourites (D290). *>
struct SongGroup
{
	String name;      // owned: the composer ("" = unknown; unused for the favourites)
	bool favorites;
	int first;        // into SongSelect.members
	int count;
	long last_played; // its most recently played piece's
}

<* A carousel card: a group's own card (entry < 0) or a piece in it. *>
struct SongRow
{
	int group;
	int entry; // index into Library.entries
}

struct SongSelect
{
	DString search;
	SongSort sort;
	List{SongGroup} groups;
	List{int} members;     // indices into Library.entries, group after group
	List{SongRow} rows;    // the carousel: every group's card, the open groups' pieces (every group's while searching)
	List{String} open;     // D293: the open groups' keys (group_key), owned
	String selected;       // hash ("" = none), owned
	bool in_favorites;     // the selection is the one in the Favourites group (else in its composer's)
	bool cursor_header;    // D293: the cursor is on a group's card (cursor_fav, cursor_name), else on the selected piece
	bool cursor_fav;
	String cursor_name;    // owned
	float scroll;          // carousel position in pixels: the cursor's card centre (glides to it)
	// D340: the wheel (a finger on touch screens) moves only the view; moving the cursor brings it back.
	bool free_view;        // the view is where the wheel / finger put it, not on the cursor
	float view;            // where it glides to then
	int view_cursor;       // the cursor's row when the view was set free
	bool drag_armed;       // touch: a press in the carousel, not (yet) a drag
	bool dragging;         // touch: the carousel follows the finger
	float drag_press_y, drag_last_y, drag_vel;
	bool entered;          // shown last frame
	bool confirm_remove;
	bool editing;          // D287: the title and composer being edited
	bool more_open;        // D316: the ⋯ menu (Edit, Remove)
	bool range_edit;       // D316: the bars typed (from / to fields) instead of the selection's label
	int seg_menu;          // D316: the segment whose right-click menu is open (-1 = none)
	bool parts_open;       // D365: the instruments panel is open (over the list of pieces)
	ulong parts_gen;       // ... the piece being read again with other parts (the loader's request; 0: none)
	String parts_pending;  // ... and the parts it is read with (owned; shown on the switches until it is in)
	float seg_menu_x, seg_menu_y;
	bool seg_renaming;     // the selected segment's chip is a name field
	bool preview_paused;   // D318: the preview doesn't play (until unpaused; kept from piece to piece)
	bool space_held;       // D402: the last Space was one held down (repeating)
	double paused_pos;     // where it was paused (song seconds; -1 = from the start)
	gfx::Rect[2] on_sheet; // the pause button and the bars' label, as last drawn (a press there isn't the sheet's)
	DString edit_title;
	DString edit_composer;
	String status;         // owned
	bool status_bad;
	// Loading the selected piece (into the play screen's state) and the D176 preview
	PreviewLoader loader;
	ulong gen;
	String loading;        // hash requested ("" = none), owned
	double changed_at;     // UI time the selection changed
	Session ses;           // the preview, on the play screen's timeline
	bool has_session;
}

fn void SongSelect.init(&self)
{
	*self = {};
	self.search.init(mem);
	self.edit_title.init(mem);
	self.edit_composer.init(mem);
	self.groups.init(mem);
	self.members.init(mem);
	self.rows.init(mem);
	self.open.init(mem);
	self.cursor_name = "".copy(mem);
	self.seg_menu = -1;
	self.paused_pos = -1;
	self.selected = "".copy(mem);
	self.loading = "".copy(mem);
	self.status = "".copy(mem);
}

fn void SongSelect.drop_preview(&self)
{
	if (self.has_session) self.ses.free();
	self.has_session = false;
}

fn void SongSelect.free(&self)
{
	self.loader.stop();
	self.drop_preview();
	if (self.parts_pending.ptr) free(self.parts_pending);
	self.search.free();
	self.edit_title.free();
	self.edit_composer.free();
	self.free_groups();
	self.groups.free();
	self.members.free();
	self.rows.free();
	foreach (o : self.open) free(o);
	self.open.free();
	foreach (s : (String[*]){ self.selected, self.loading, self.status, self.cursor_name }) free(s);
}

fn void SongSelect.free_groups(&self)
{
	foreach (&g : self.groups) free(g.name);
	self.groups.clear();
}

fn void SongSelect.set_status(&self, String s, bool bad)
{
	free(self.status);
	self.status = s.copy(mem);
	self.status_bad = bad;
}

<* After an import: the piece is selected in song select, with the outcome as its status line. *>
fn void App.songs_imported(&self, String hash, String status, bool bad)
{
	SongSelect* ss = &self.songs;
	ss.set_status(status, bad);
	ss.search.clear();
	self.songs_refresh();
	self.songs_select(hash);
	ss.scroll = self.songs_cursor_y();
}

<* Opens song select (the main menu's Play). *>
fn void App.songs_open(&self)
{
	self.screen = SONGS;
}

<* The first frame on the screen: the list, the search field takes letters, the carousel takes up / down. *>
fn void App.songs_enter(&self)
{
	SongSelect* ss = &self.songs;
	ss.loader.start();
	foreach (srt : SongSort::values) if (srt.config_name() == self.settings.songs_sort) ss.sort = srt; // kept in the config
	self.songs_refresh();
	ss.scroll = self.songs_cursor_y();
	self.ui.focus = self.ui.id(SONGS_SEARCH);
	self.ui.nav_focus = self.ui.id(SONGS_LIST);
	ss.changed_at = gfx::time() - PREVIEW_DELAY; // the preview starts at once
	free(ss.loading);
	ss.loading = "".copy(mem);
}

<* Leaving the screen: the preview stops, the setup is saved. *>
fn void App.songs_leave(&self)
{
	SongSelect* ss = &self.songs;
	self.songs_stop_preview();
	if (self.play_screen.loaded) self.play_save_options();
	ss.confirm_remove = false;
	ss.editing = false;
	if (self.ui.focus == self.ui.id(SONGS_SEARCH)) self.ui.focus = 0;
}

<* A piece card's second line; the composer only where the group isn't the composer's (Favourites). *>
fn String song_sub(library::Entry* e, bool with_composer)
{
	int secs = (int)e.duration_s;
	String fmt = e.format == "musicxml" ? "MusicXML" : "MIDI";
	if (with_composer && e.composer.len) return string::tformat("%s  ·  %s  ·  %d:%02d", e.composer, fmt, secs / 60, secs % 60);
	return string::tformat("%s  ·  %d:%02d", fmt, secs / 60, secs % 60);
}

<*
 D389: a file name that fits width: the extension kept, the end of the rest replaced by "…" when too long;
 "" when not even "…" and the extension fit.
*>
fn String fit_file_name(Font* f, String s, float size, float width)
{
	if (f.measure(s, size) <= width) return s;
	usz dot = s.len;
	while (dot > 1 && s[dot - 1] != '.') dot--;
	String ext = dot > 1 ? s[dot - 1..] : "";
	String stem = s[:s.len - ext.len];
	// Where characters end in the stem; the earlier it is cut, the narrower: a binary search for the latest cut
	// that fits.
	List{sz} ends;
	ends.tinit();
	for (sz i = 1; i < stem.len; i++) if ((stem[i] & 0xC0) != 0x80) ends.push(i);
	if (f.measure(string::tformat("…%s", ext), size) > width) return "";
	sz lo = 0;           // cuts that fit: ends[..lo - 1]
	sz hi = ends.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (f.measure(string::tformat("%s…%s", stem[:ends[mid]], ext), size) <= width)
		{
			lo = mid + 1;
		}
		else
		{
			hi = mid;
		}
	}
	return lo == 0 ? string::tformat("…%s", ext) : string::tformat("%s…%s", stem[:ends[lo - 1]], ext);
}

<*
 The carousel's groups (D289-D291): the pieces matching the search (title or composer), a Favourites group first,
 then one group per composer, in the chosen order. The selection stays where it is when still shown; else the
 first piece is selected.
*>
fn void App.songs_refresh(&self)
{
	SongSelect* ss = &self.songs;
	// The cursor's group card stays where it is on the screen (songs_rows).
	library::Entry* cur = ss.selected.len ? self.library.find(ss.selected) : null;
	bool anchor_fav = ss.cursor_header ? ss.cursor_fav : ss.in_favorites;
	String anchor_name = ss.cursor_header ? ss.cursor_name.tcopy() : cur ? cur.composer.tcopy() : "";
	float anchor_y = self.songs_header_y(anchor_fav, anchor_name);
	ss.free_groups();
	ss.members.clear();
	ss.rows.clear();
	library::Entry[] es = self.library.entries.array_view();
	String q = ss.search.str_view().trim();
	List{int} found;
	found.tinit();
	foreach (i, &e : es)
	{
		if (q.len && !ui::contains_nocase(e.title, q) && !ui::contains_nocase(e.composer, q)) continue;
		found.push((int)i);
	}
	// D290: the favourites.
	List{int} favs;
	favs.tinit();
	foreach (k : found) if (es[k].favorite) favs.push(k);
	sort_pieces(favs.array_view(), es, ss.sort);
	if (favs.len())
	{
		ss.groups.push({ .name = "".copy(mem), .favorites = true, .first = 0, .count = (int)favs.len() });
		foreach (k : favs) ss.members.push(k);
	}
	// By composer, unknown last; the pieces in each in the sort's order.
	int[] v = found.array_view();
	for (sz a = 1; a < v.len; a++)
	{
		int x = v[a];
		sz b = a;
		while (b > 0 && composer_before(es[x].composer, es[v[b - 1]].composer)) { v[b] = v[b - 1]; b--; }
		v[b] = x;
	}
	List{SongGroup} comps;
	comps.tinit();
	sz start = 0;
	for (sz i = 1; i <= v.len; i++)
	{
		if (i < v.len && es[v[i]].composer == es[v[start]].composer) continue;
		sort_pieces(v[start:i - start], es, ss.sort);
		long last = 0;
		foreach (k : v[start:i - start]) last = math::max(last, es[k].last_played);
		comps.push({ .name = es[v[start]].composer, .first = (int)start, .count = (int)(i - start), .last_played = last });
		start = i;
	}
	// D291: by last played, the group with the most recently played piece first (stable: A-Z otherwise).
	if (ss.sort == LAST_PLAYED)
	{
		SongGroup[] g = comps.array_view();
		for (sz a = 1; a < g.len; a++)
		{
			SongGroup x = g[a];
			sz b = a;
			while (b > 0 && x.last_played > g[b - 1].last_played) { g[b] = g[b - 1]; b--; }
			g[b] = x;
		}
	}
	foreach (g : comps)
	{
		int first = (int)ss.members.len();
		foreach (k : v[(sz)g.first:(sz)g.count]) ss.members.push(k);
		ss.groups.push({ .name = g.name.copy(mem), .first = first, .count = g.count, .last_played = g.last_played });
	}
	// The selection: kept when still shown (in its composer's group when no longer a favourite).
	if (cur && ss.in_favorites && !cur.favorite) ss.in_favorites = false;
	if (ss.cursor_header && self.songs_group_of(ss.cursor_fav, ss.cursor_name) < 0) ss.cursor_header = false;
	if (self.songs_sel_group() < 0 || self.songs_sel_index() < 0)
	{
		ss.in_favorites = false;
		if (self.songs_sel_group() < 0 || self.songs_sel_index() < 0)
		{
			if (ss.groups.len())
			{
				SongGroup* g = &ss.groups[0];
				self.songs_select(es[ss.members[(sz)(g.first)]].hash, g.favorites);
			}
			else
			{
				self.songs_select("", false);
			}
		}
	}
	self.songs_rows(anchor_fav, anchor_name, anchor_y);
}

<* Pieces in the sort's order (D175, D291). *>
fn void sort_pieces(int[] v, library::Entry[] es, SongSort sort)
{
	for (sz a = 1; a < v.len; a++)
	{
		int x = v[a];
		sz b = a;
		while (b > 0 && song_before(&es[x], &es[v[b - 1]], sort)) { v[b] = v[b - 1]; b--; }
		v[b] = x;
	}
}

fn bool song_before(library::Entry* a, library::Entry* b, SongSort sort)
{
	if (sort == LAST_PLAYED && a.last_played != b.last_played) return a.last_played > b.last_played; // recent first, never last
	return compare_nocase(a.title, b.title) < 0;
}

<* D308: composers A-Z by the name as shown ("Ludwig van Beethoven" under L), unknown ("") last. *>
fn bool composer_before(String a, String b)
{
	if (a.len == 0 || b.len == 0) return a.len > b.len;
	return compare_nocase(a, b) < 0;
}

fn int compare_nocase(String a, String b)
{
	for (sz i = 0; i < math::min(a.len, b.len); i++)
	{
		char x = a[i] >= 'A' && a[i] <= 'Z' ? a[i] + 32 : a[i];
		char y = b[i] >= 'A' && b[i] <= 'Z' ? b[i] + 32 : b[i];
		if (x != y) return (int)x - (int)y;
	}
	return (int)a.len - (int)b.len;
}

<* The group a piece is shown in: the Favourites (fav) or its composer's; -1 = none. *>
fn int App.songs_group_of(&self, bool fav, String composer)
{
	foreach (i, &g : self.songs.groups)
	{
		if (g.favorites == fav && (fav || g.name == composer)) return (int)i;
	}
	return -1;
}

<* The selected piece's group (-1 = not shown). *>
fn int App.songs_sel_group(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	return e ? self.songs_group_of(ss.in_favorites, e.composer) : -1;
}

<* The selected piece's position in its group (-1 = not in it). *>
fn int App.songs_sel_index(&self)
{
	SongSelect* ss = &self.songs;
	int gi = self.songs_sel_group();
	if (gi < 0) return -1;
	SongGroup* g = &ss.groups[gi];
	for (int k = 0; k < g.count; k++)
	{
		if (self.library.entries[ss.members[(sz)(g.first + k)]].hash == ss.selected) return k;
	}
	return -1;
}

<* The selected piece's card in the carousel (-1 = not shown: its group is closed). *>
fn int App.songs_sel_row(&self)
{
	SongSelect* ss = &self.songs;
	int gi = self.songs_sel_group();
	foreach (i, r : ss.rows)
	{
		if (r.group == gi && r.entry >= 0 && self.library.entries[r.entry].hash == ss.selected) return (int)i;
	}
	return -1;
}

<* A group's own card in the carousel as it is now (-1 = none). *>
fn int App.songs_header_row(&self, bool fav, String composer)
{
	SongSelect* ss = &self.songs;
	foreach (i, r : ss.rows)
	{
		if (r.entry >= 0 || r.group >= ss.groups.len()) continue;
		SongGroup* g = &ss.groups[r.group];
		if (g.favorites == fav && (fav || g.name == composer)) return (int)i;
	}
	return -1;
}

<* The card the cursor is on (D293): a group's, or the selected piece's (its group's when that is closed). *>
fn int App.songs_cursor_row(&self)
{
	SongSelect* ss = &self.songs;
	if (ss.cursor_header)
	{
		int r = self.songs_header_row(ss.cursor_fav, ss.cursor_name);
		if (r >= 0) return r;
	}
	int r = self.songs_sel_row();
	if (r >= 0) return r;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	if (e) r = self.songs_header_row(ss.in_favorites, e.composer);
	return math::max(r, 0);
}

fn float row_height(SongRow r) => r.entry < 0 ? GROUP_H : CARD_H;

<* The centre of a card, in pixels from the carousel's top (D294: group cards are lower than pieces'). *>
fn float App.songs_row_y(&self, int row)
{
	SongSelect* ss = &self.songs;
	float y = 0;
	for (int i = 0; i < row && i < ss.rows.len(); i++) y += row_height(ss.rows[i]) + CARD_GAP;
	return row < ss.rows.len() ? y + row_height(ss.rows[row]) / 2 : y;
}

fn float App.songs_cursor_y(&self) => self.songs.rows.len() ? self.songs_row_y(self.songs_cursor_row()) : 0;

<* A group's card centre (-1 = not shown). *>
fn float App.songs_header_y(&self, bool fav, String composer)
{
	int r = self.songs_header_row(fav, composer);
	return r >= 0 ? self.songs_row_y(r) : -1;
}

<* The key a group is remembered open by: the composer, or "\x01" for the Favourites. *>
fn String group_key(SongGroup* g) => g.favorites ? "\x01" : g.name;

fn bool App.songs_is_open(&self, SongGroup* g)
{
	foreach (o : self.songs.open) if (o == group_key(g)) return true;
	return false;
}

fn void App.songs_set_open(&self, SongGroup* g, bool on)
{
	SongSelect* ss = &self.songs;
	String key = group_key(g);
	foreach (i, o : ss.open)
	{
		if (o != key) continue;
		if (on) return;
		free(o);
		ss.open.remove_at(i);
		return;
	}
	if (on) ss.open.push(key.copy(mem));
}

<*
 The cards: every group's own card, each open group's pieces after it (every group's while searching). The card of
 the group named by the anchor (its centre was at anchor_y, -1 = none) keeps its place on the screen: a group opening
 or closing above it doesn't make the carousel jump.
*>
fn void App.songs_rows(&self, bool anchor_fav, String anchor_name, float anchor_y)
{
	SongSelect* ss = &self.songs;
	ss.rows.clear();
	bool all = ss.search.str_view().trim().len > 0;
	foreach (i, &g : ss.groups)
	{
		ss.rows.push({ (int)i, -1 });
		if (!all && !self.songs_is_open(g)) continue;
		for (int k = 0; k < g.count; k++) ss.rows.push({ (int)i, ss.members[(sz)(g.first + k)] });
	}
	float now = self.songs_header_y(anchor_fav, anchor_name);
	if (anchor_y >= 0 && now >= 0) ss.scroll += now - anchor_y;
}

<* Selects a piece in the Favourites group (fav) or its composer's; its group opens and the cursor goes to it. *>
fn void App.songs_select(&self, String hash, bool fav = false)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = hash.len ? self.library.find(hash) : null;
	String composer = e ? e.composer.tcopy() : "";
	float anchor = self.songs_header_y(fav, composer);
	ss.cursor_header = false;
	if (ss.selected != hash)
	{
		free(ss.selected);
		ss.selected = hash.copy(mem);
		ss.changed_at = gfx::time();
		ss.paused_pos = -1;
		ss.confirm_remove = false;
		ss.editing = false;
		// The preview of the old one stops at once; its setup is kept.
		self.songs_stop_preview();
		if (self.play_screen.loaded) self.play_save_options();
		free(ss.loading);
		ss.loading = "".copy(mem);
	}
	ss.in_favorites = fav;
	int gi = self.songs_group_of(fav, composer);
	if (gi >= 0) self.songs_set_open(&ss.groups[gi], true);
	self.songs_rows(fav, composer, anchor);
}

<* The cursor onto a group's card (the selection stays). *>
fn void App.songs_cursor_to_group(&self, int gi)
{
	SongSelect* ss = &self.songs;
	SongGroup* g = &ss.groups[gi];
	ss.cursor_header = true;
	ss.cursor_fav = g.favorites;
	free(ss.cursor_name);
	ss.cursor_name = g.name.copy(mem);
}

<* D293: up / down move over the cards, groups' and pieces'; a piece reached is selected. *>
fn void App.songs_move(&self, int by)
{
	SongSelect* ss = &self.songs;
	if (ss.rows.len() == 0) return;
	int to = math::clamp(self.songs_cursor_row() + by, 0, (int)ss.rows.len() - 1);
	SongRow r = ss.rows[to];
	if (r.entry < 0)
	{
		self.songs_cursor_to_group(r.group);
		return;
	}
	self.songs_select(self.library.entries[r.entry].hash, ss.groups[r.group].favorites);
}

<* D293: Page Up / Page Down: the previous / next group's card. *>
fn void App.songs_move_group(&self, int by)
{
	SongSelect* ss = &self.songs;
	if (ss.rows.len() == 0) return;
	int cur = ss.rows[self.songs_cursor_row()].group;
	int to = math::clamp(cur + by, 0, (int)ss.groups.len() - 1);
	// From a piece, Page Up goes to its own group's card first.
	if (by < 0 && !ss.cursor_header) to = cur;
	self.songs_cursor_to_group(to);
}

<* D293: opens or closes a group; its card stays where it is. *>
fn void App.songs_open_group(&self, int gi, bool on)
{
	SongSelect* ss = &self.songs;
	SongGroup* g = &ss.groups[gi];
	if (self.songs_is_open(g) == on) return;
	String name = g.name.tcopy();
	bool fav = g.favorites;
	float anchor = self.songs_header_y(fav, name);
	self.songs_set_open(g, on);
	self.songs_rows(fav, name, anchor);
}

<* D293: nav right opens or closes the cursor's group; from one of its pieces it closes it (the cursor goes to its card). *>
fn void App.songs_group_key(&self)
{
	SongSelect* ss = &self.songs;
	if (ss.rows.len() == 0) return;
	SongRow r = ss.rows[self.songs_cursor_row()];
	if (r.entry >= 0) self.songs_cursor_to_group(r.group);
	self.songs_open_group(r.group, r.entry >= 0 ? false : !self.songs_is_open(&ss.groups[r.group]));
}

<* Enter: a group's card opens or closes, a piece plays. *>
fn void App.songs_confirm(&self)
{
	SongSelect* ss = &self.songs;
	if (ss.rows.len() == 0) return;
	SongRow r = ss.rows[self.songs_cursor_row()];
	if (r.entry < 0)
	{
		self.songs_open_group(r.group, !self.songs_is_open(&ss.groups[r.group]));
		return;
	}
	self.songs_play();
}

<* D290: the selected piece in or out of the favourites (Ctrl+D or the star). *>
fn void App.songs_toggle_favorite(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	if (!e) return;
	self.library.set_favorite(e.hash, !e.favorite);
	self.songs_refresh();
}

<* D287: editing the selected piece's title and composer. *>
fn void App.songs_start_edit(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	if (!e) return;
	ss.edit_title.clear();
	ss.edit_title.append(e.title);
	ss.edit_composer.clear();
	ss.edit_composer.append(e.composer);
	ss.editing = true;
	self.ui.focus = self.ui.id("##edit-title");
}

fn void App.songs_save_edit(&self)
{
	SongSelect* ss = &self.songs;
	ss.editing = false;
	self.ui.focus = 0;
	if (!ss.selected.len) return;
	self.library.set_meta(ss.selected, ss.edit_title.str_view(), ss.edit_composer.str_view());
	self.songs_refresh();
}

<* Play: the run with the setup (D224, D240); the piece is read now if it isn't loaded yet. *>
fn void App.songs_play(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	if (!e) return;
	if (!self.songs_loaded() && !self.play_load(e.file, e.dir))
	{
		ss.set_status(self.play_screen.error, true);
		return;
	}
	self.songs_leave();
	self.library.touch_played(e.hash);
	self.play_start_run();
}

fn void App.songs_remove(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	ss.confirm_remove = false;
	if (!e) return;
	// The next piece takes its place (in the same group while it has pieces left).
	bool fav = ss.in_favorites;
	String composer = e.composer.tcopy();
	int at = self.songs_sel_index();
	String title = e.title.tcopy();
	self.songs_stop_preview();
	if (self.songs_loaded()) self.play_screen.free(); // its folder goes
	if (catch err = self.library.remove(ss.selected))
	{
		ss.set_status(string::tformat(i18n::tr("songs.remove_failed"), title, err), true);
		return;
	}
	ss.set_status(string::tformat(i18n::tr("songs.removed"), title), false);
	free(ss.selected);
	ss.selected = "".copy(mem);
	self.songs_refresh();
	int gi = self.songs_group_of(fav, composer);
	if (gi >= 0)
	{
		SongGroup* g = &ss.groups[gi];
		self.songs_select(self.library.entries[ss.members[(sz)(g.first + math::clamp(at, 0, g.count - 1))]].hash, fav);
	}
}

// ---------------------------------------------------------------------------------------------
// D365: instruments

<* Drops a piece being read again with other parts (another piece was chosen, or it is in). *>
fn void SongSelect.cancel_parts(&self)
{
	self.parts_gen = 0;
	if (self.parts_pending.ptr) free(self.parts_pending);
	self.parts_pending = {};
}

<* The piece read again with other parts, once the loader has it (play_set_part asked for it). *>
fn void App.songs_take_parts(&self)
{
	SongSelect* ss = &self.songs;
	if (!ss.parts_gen) return;
	// The loader keeps only its newest request: once another piece was asked for, this one is gone.
	if (ss.loader.want_gen != ss.parts_gen || !self.songs_loaded())
	{
		ss.cancel_parts();
		return;
	}
	Score s;
	bool ok;
	fault err;
	if (!ss.loader.take(ss.parts_gen, &s, &ok, &err)) return;
	ss.cancel_parts();
	if (!ok)
	{
		ss.set_status(string::tformat(i18n::tr("common.read_failed"), self.play_screen.source, err), true);
		return;
	}
	self.play_apply_parts(s);
}

// ---------------------------------------------------------------------------------------------
// D176 preview

<* The selected piece is the one loaded on the play screen. *>
fn bool App.songs_loaded(&self)
{
	SongSelect* ss = &self.songs;
	PlayScreen* p = &self.play_screen;
	if (!p.loaded || !ss.selected.len) return false;
	library::Entry* e = self.library.find(ss.selected);
	return e && p.source == e.file;
}

<* Loads the selection once it has settled (in the background), then plays its preview. *>
fn void App.songs_preview(&self)
{
	SongSelect* ss = &self.songs;
	self.songs_take_parts();
	double t = gfx::time();
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	if (e && ss.loading != ss.selected && t - ss.changed_at >= PREVIEW_DELAY)
	{
		free(ss.loading);
		ss.loading = ss.selected.copy(mem);
		if (self.songs_loaded())
		{
			self.songs_restart_preview();
		}
		else
		{
			ss.gen = ss.loader.request(e.file, self.piece_parts_setup(e.hash));
		}
	}
	if (e && ss.loading == ss.selected && !self.songs_loaded())
	{
		bool ok;
		fault err;
		Score s;
		if (ss.loader.take(ss.gen, &s, &ok, &err))
		{
			if (ok)
			{
				self.play_load_score(s, e.file, e.dir);
				self.songs_restart_preview();
			}
			else
			{
				ss.set_status(string::tformat(i18n::tr("common.read_failed"), e.file, err), true);
			}
		}
	}
	if (!ss.has_session) return;
	ss.ses.update(self.play_now());
	self.songs_flush();
}

<* Where the preview plays from when asked for song second `at`: there, if that is in what it plays, or its start. *>
fn double App.songs_preview_from(&self, double at) => at >= self.run_from() && at < self.run_to() ? at : self.run_from();

<* D247: the preview plays the marked bars once (or the piece from its start); from `at` (song seconds) when given. *>
fn void App.songs_restart_preview(&self, double at = -1)
{
	SongSelect* ss = &self.songs;
	PlayScreen* p = &self.play_screen;
	self.songs_stop_preview();
	if (ss.preview_paused) return; // D318
	if (!p.loaded || self.screen != SONGS) return;
	ss.ses.init(&p.tl, LISTEN, LISTEN, 1, false);
	ss.has_session = true;
	ss.ses.set_end(self.run_to());
	double now = self.play_now();
	ss.ses.start(now, self.songs_preview_from(at));
	p.preview_manual = false; // D317: the sheet follows it again
	self.songs_flush();
}

<* D318: the preview's pause button, and Space (D402): pausing stops it where it is; playing goes on from there. Played
   to its end, it plays again. *>
fn void App.songs_toggle_preview(&self)
{
	SongSelect* ss = &self.songs;
	if (!ss.preview_paused && ss.has_session && ss.ses.state == FINISHED)
	{
		self.songs_restart_preview();
		return;
	}
	if (ss.preview_paused)
	{
		ss.preview_paused = false;
		self.songs_restart_preview(ss.paused_pos);
		return;
	}
	ss.paused_pos = ss.has_session ? ss.ses.pos : -1;
	ss.preview_paused = true;
	self.songs_stop_preview();
}

<* D319: the preview from song second `at` (paused: it will go on from there). *>
fn void App.songs_seek_preview(&self, double at)
{
	SongSelect* ss = &self.songs;
	if (ss.preview_paused)
	{
		ss.paused_pos = at;
		return;
	}
	self.songs_restart_preview(at);
}

fn void App.songs_stop_preview(&self)
{
	SongSelect* ss = &self.songs;
	if (!ss.has_session) return;
	self.play_stop_sound();
	ss.drop_preview();
}

<* What the preview wants to sound, without clicks. *>
fn void App.songs_flush(&self)
{
	SongSelect* ss = &self.songs;
	if (self.audio)
	{
		Audio* a = self.audio;
		foreach (&o : ss.ses.out)
		{
			ulong frame = (ulong)math::max(o.at * a.sample_rate, 1.0);
			switch (o.kind)
			{
				case CLEAR: a.clear_scheduled();
				case SILENCE:
					a.clear_scheduled();
					silence_score(a);
				case CHANNEL_OFF: a.channel_notes_off(o.channel);
				case NOTE_ON: a.schedule({ .kind = NOTE_ON, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case NOTE_OFF: a.schedule({ .kind = NOTE_OFF, .channel = o.channel, .a = o.a }, frame);
				case PEDAL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = 64, .b = o.a ? (char)127 : (char)0 }, frame);
				case CONTROL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case PROGRAM: a.schedule({ .kind = PROGRAM, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case BEND: a.schedule({ .kind = PITCH_BEND, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case CLICK: break;
			}
		}
	}
	ss.ses.out.clear();
}

// ---------------------------------------------------------------------------------------------
// Drawing

fn void App.draw_song_select(&self)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	// The key that brought us here must not act here too.
	bool fresh = !ss.entered;
	if (fresh) self.songs_enter();
	ss.entered = true;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	ulong search_id = u.id(SONGS_SEARCH);
	ulong list_id = u.id(SONGS_LIST);
	// Letters always search (and the field keeps the keys from the bindings, also under the remove dialog).
	if (u.focus == 0) u.focus = search_id;
	if (!fresh) self.songs_keys(list_id);
	if (self.screen != SONGS) return; // left by a key
	self.songs_preview();
	// D177: under the remove dialog the screen gets no input.
	// D365: neither under the instruments panel (it lies over the list of pieces).
	bool instruments = self.songs_loaded() && self.play_screen.score.has_instruments();
	if (ss.parts_open && self.songs_loaded() && !instruments) ss.parts_open = false;
	bool parts_panel = ss.parts_open && instruments && !ss.confirm_remove;
	bool modal = ss.confirm_remove || parts_panel;
	UiInput saved;
	if (modal) saved = u.suspend_input();

	String heading = i18n::tr("screen.songs");
	u.text_in(&self.fonts.bold, heading, { 40, 16, 400, 34 }, 26, u.theme.text);
	// D276: everything played, beside the heading.
	Totals all = self.history.totals();
	float after = 40 + self.fonts.bold.measure(heading, 26) + 24;
	u.text_in(&self.fonts.regular, string::tformat(i18n::tr("songs.all_totals"), played_time(all.seconds), all.attempts),
	          { after, 20, math::max(w * 0.55f - after - 16, 0.0f), 28 }, 15, u.theme.text_dim);
	// Search and sort (top right); D244: the panel takes about half the screen.
	float right_x = w * 0.55f;
	u.push_layout({ right_x, 18, w - right_x - 40, u.theme.widget_h });
	u.begin_row(u.theme.widget_h);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, math::max(200.0f, l.area.w - 300), u.theme.widget_h });
	if (u.text_input(SONGS_SEARCH, &ss.search, i18n::tr("songs.search"), keep_focus: true, nav: false)) self.songs_refresh();
	u.pop_layout();
	foreach (srt : SongSort::values)
	{
		String label = string::tformat("%s##sort-%s", i18n::tr(srt.key), srt.key);
		if (u.button(label, 0, ss.sort == srt))
		{
			ss.sort = srt;
			free(self.settings.songs_sort);
			self.settings.songs_sort = srt.config_name().copy(mem);
			self.songs_refresh();
		}
	}
	u.end_row();
	u.pop_layout();

	gfx::Rect details = { 40, 72, right_x - 64, h - 112 };
	gfx::Rect carousel = { right_x, 72, w - right_x - 24, h - 112 };
	self.draw_song_carousel(carousel, list_id);
	self.draw_song_details(details);
	if (ss.status.len)
	{
		u.text_in(&self.fonts.regular, ss.status, { 40, h - 36, w - 260, 22 }, 15, ss.status_bad ? u.theme.bad : u.theme.good);
	}
	if (modal)
	{
		u.resume_input(saved);
		if (parts_panel)
		{
			self.draw_parts_panel(carousel);
		}
		else
		{
			self.draw_remove_confirm(w, h);
		}
	}
}

<* Pause/back: cancels the remove dialog, else the title / composer editing, else stops editing a setup field (D101), else clears the search, else goes
   to the main menu. *>
fn void App.songs_back(&self)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	if (ss.confirm_remove)
	{
		ss.confirm_remove = false;
	}
	else if (ss.parts_open)
	{
		ss.parts_open = false;
	}
	else if (ss.editing)
	{
		ss.editing = false;
		u.focus = 0;
	}
	else if (u.focus != 0 && u.focus != u.id(SONGS_SEARCH))
	{
		u.focus = 0;
	}
	else if (ss.search.len())
	{
		ss.search.clear();
		self.songs_refresh();
	}
	else
	{
		self.songs_leave();
		self.screen = MENU;
		u.nav_focus = u.id(i18n::tr("menu.play"));
	}
}

<*
 D402 (owner: "add "space" as a keybind to pause/play the preview, right now space starts searching in the search
 bar"): with an empty search Space pauses and plays the preview; the character doesn't reach the field. After other
 letters it is typed as usual ("ode to joy"). Held down it counts once.
*>
fn void App.songs_space(&self)
{
	SongSelect* ss = &self.songs;
	UiInput* in = &self.ui.in;
	bool empty = ss.search.len() == 0;
	int kept = 0;
	for (int i = 0; i < in.key_count; i++)
	{
		ui::UiKey k = in.keys[i];
		if (k.key == gfx::KEY_SPACE) ss.space_held = k.repeat;
		if (k.key == 0 && k.codepoint == ' ' && empty)
		{
			if (!ss.space_held) self.songs_toggle_preview();
			continue;
		}
		if (k.key == 0) empty = false;
		in.keys[kept++] = k;
	}
	in.key_count = kept;
}

<* Keys of the screen (bindings are off while the search field has the letters, as in the file browser; only
   Pause/back gets through, handle_global_keys). *>
fn void App.songs_keys(&self, ulong list_id)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	if (ss.confirm_remove)
	{
		// The dialog: Enter removes (Pause/back cancels, songs_back).
		if (u.key_pressed(gfx::KEY_ENTER) || u.key_pressed(gfx::KEY_KP_ENTER)) self.songs_remove();
		return;
	}
	if (ss.editing) return; // the title and composer fields have the keys
	if (u.focus == u.id(SONGS_SEARCH)) self.songs_space();
	foreach (k : u.in.keys[:u.in.key_count])
	{
		// The menu directions as bound (bindings are off while the search field has the keys), except keys that type
		// into it; left / right only with an empty search (else they move in it). In the carousel up / down move over
		// the cards and right opens or closes a group (D293); left goes to the panel, where all four navigate as on
		// any other screen.
		bool list = u.nav_focus == list_id || u.nav_focus == 0;
		if (!ui::types_text(k.key, k.mods))
		{
			NavDir d = NONE;
			if (self.bindings.key_matches(NAV_UP, k.key, k.mods)) d = UP;
			if (self.bindings.key_matches(NAV_DOWN, k.key, k.mods)) d = DOWN;
			if (ss.search.len() == 0 && self.bindings.key_matches(NAV_LEFT, k.key, k.mods)) d = LEFT;
			if (ss.search.len() == 0 && self.bindings.key_matches(NAV_RIGHT, k.key, k.mods)) d = RIGHT;
			if (d != NONE)
			{
				switch
				{
					case !list || d == LEFT: u.nav(d);
					case d == UP: self.songs_move(-1);
					case d == DOWN: self.songs_move(1);
					default: self.songs_group_key();
				}
				continue;
			}
		}
		bool ctrl = k.mods == gfx::MOD_CONTROL;
		switch (k.key)
		{
			case gfx::KEY_PAGE_UP: self.songs_move_group(-1);
			case gfx::KEY_PAGE_DOWN: self.songs_move_group(1);
			case gfx::KEY_D: if (ctrl) self.songs_toggle_favorite();
			case gfx::KEY_TAB: if (k.mods == 0) { u.nav(NEXT); } else if (k.mods == gfx::MOD_SHIFT) { u.nav(PREV); }
			case gfx::KEY_ENTER:
			case gfx::KEY_KP_ENTER:
				if (k.mods != 0) break;
				if (u.nav_focus == list_id || u.nav_focus == 0) { self.songs_confirm(); } else { u.nav_confirm(); }
				return;
			case gfx::KEY_DELETE:
				if (k.mods == 0 && ss.search.len() == 0 && ss.selected.len) ss.confirm_remove = true;
			default: break;
		}
	}
}

fn void App.draw_song_carousel(&self, gfx::Rect area, ulong list_id)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	u.nav_item(list_id, area);
	if (u.nav_take(list_id, UP)) self.songs_move(-1);
	if (u.nav_take(list_id, DOWN)) self.songs_move(1);
	if (u.nav_take(list_id, RIGHT)) self.songs_group_key(); // D293 (left moves to the panel as before)
	if (u.nav_activated(list_id)) self.songs_confirm();
	int n = (int)ss.rows.len();
	if (n == 0)
	{
		String msg = i18n::tr(self.library.entries.len() ? "songs.no_match" : u.touch ? "songs.empty_touch" : "songs.empty");
		float size = math::min(18.0f, 18 * (area.w - 16) / math::max(1.0f, self.fonts.regular.measure(msg, 18)));
		u.text_in(&self.fonts.regular, msg, { area.x, area.y + area.h / 2 - 20, area.w, 40 }, size, u.theme.text_dim, 1);
		return;
	}
	int cursor = self.songs_cursor_row();
	int sel = self.songs_sel_row();
	float pitch = CARD_H + CARD_GAP;
	// D340: the wheel and a finger move the view only; the cursor moving (keys, MIDI, a click) brings it back.
	if (ss.free_view && cursor != ss.view_cursor) ss.free_view = false;
	float lo = self.songs_row_y(0);
	float hi = self.songs_row_y(n - 1);
	if (u.mouse_over(area) && u.in.scroll != 0 && !ss.confirm_remove)
	{
		if (!ss.free_view) ss.view = ss.scroll;
		ss.free_view = true;
		ss.view_cursor = cursor;
		ss.view = math::clamp(ss.view - u.in.scroll * pitch * WHEEL_CARDS, lo, hi);
	}
	bool tap = false; // touch: a press let go without dragging (cards act on it instead of the press)
	if (u.touch && !ss.confirm_remove)
	{
		if (u.in.pressed && u.mouse_over(area))
		{
			ss.drag_armed = true;
			ss.drag_press_y = ss.drag_last_y = u.in.my;
			ss.drag_vel = 0;
		}
		if (ss.drag_armed && u.in.down && !ss.dragging && math::abs(u.in.my - ss.drag_press_y) > ui::TOUCH_SLOP)
		{
			ss.dragging = true;
			if (!ss.free_view) ss.view = ss.scroll;
			ss.free_view = true;
			ss.view_cursor = cursor;
		}
		if (ss.dragging)
		{
			float dy = u.in.my - ss.drag_last_y;
			ss.drag_last_y = u.in.my;
			ss.view = ss.scroll = math::clamp(ss.view - dy, lo, hi);
			if (u.dt > 0) ss.drag_vel += (dy / u.dt - ss.drag_vel) * 0.5f;
		}
		if (!u.in.down)
		{
			if (ss.dragging) ss.view = math::clamp(ss.view - ss.drag_vel * ui::FLING_TIME, lo, hi);
			tap = ss.drag_armed && !ss.dragging && u.in.released;
			ss.drag_armed = ss.dragging = false;
		}
	}
	float target = ss.free_view ? ss.view : self.songs_row_y(cursor);
	float k = 1 - math::exp(-12 * u.dt);
	if (!ss.dragging) ss.scroll += (target - ss.scroll) * k;
	if (math::abs(target - ss.scroll) < 0.05f) ss.scroll = target;
	// A card acts on a press (touch: on a tap, so that dragging the list picks nothing).
	bool act = u.touch ? tap : u.in.pressed;
	float centre = area.y + area.h / 2;
	self.r.push_clip(area);
	float top = 0; // the card's top, from the carousel's top
	for (int i = 0; i < n; i++)
	{
		SongRow row = ss.rows[i];
		float h = row_height(row);
		float y = centre + top - ss.scroll;
		top += h + CARD_GAP;
		if (y + h < area.y || y > area.bottom()) continue;
		SongGroup* g = &ss.groups[row.group];
		// osu!-like: the cursor's card stands out to the left, the others curve away to the right.
		float d = (y + h / 2 - centre) / pitch;
		float inset = 40 + math::min(math::abs(d), 5.0f) * math::min(math::abs(d), 5.0f) * 6;
		bool at = i == cursor;
		gfx::Rect card = { area.x + inset - (at ? 30 : 0), y, area.w - inset + (at ? 30 : 0), h };
		bool over = u.mouse_over(card) && u.mouse_over(area) && !ss.confirm_remove;
		if (row.entry < 0)
		{
			// D294: a group's card: lower, flat, a band of the accent colour with an open / closed arrow and the count
			// at the right; pieces are rounder cards further right.
			bool is_open = ss.search.len() > 0 || self.songs_is_open(g);
			Color bg = u.theme.accent.mix(u.theme.bg_top, at ? 0.45f : over ? 0.7f : 0.82f);
			self.r.rounded_rect(card, 4, bg);
			self.r.rect({ card.x, card.y, 5, card.h }, u.theme.accent);
			String name = g.favorites ? string::tformat("★ %s", i18n::tr("songs.favorites"))
			                          : g.name.len ? g.name : i18n::tr("songs.unknown_composer");
			u.text_in(&self.fonts.bold, is_open ? "▼" : "▶", { card.x + 18, card.y, 20, card.h }, 14, u.theme.accent, 0.5f);
			u.text_in(&self.fonts.bold, name, { card.x + 46, card.y, card.w - 170, card.h }, 19, u.theme.text, 0);
			String count = string::tformat(i18n::tr(g.count == 1 ? "songs.group_count_one" : "songs.group_count"), g.count);
			u.text_in(&self.fonts.regular, count, { card.right() - 140, card.y, 120, card.h }, 15, u.theme.text_dim, 1);
			if (over && act)
			{
				self.songs_cursor_to_group(row.group);
				self.songs_open_group(row.group, !self.songs_is_open(g));
				self.r.pop_clip();
				return;
			}
			continue;
		}
		library::Entry* e = &self.library.entries[row.entry];
		card.x += PIECE_INDENT;
		card.w -= PIECE_INDENT;
		Color bg = at ? u.theme.accent.mix(u.theme.bg_top, 0.55f) : u.theme.panel.mix(u.theme.bg_top, over ? 0.0f : 0.25f);
		self.r.rounded_rect(card, 12, bg);
		if (i == sel) self.r.rounded_rect({ card.x, card.y, 6, card.h }, 3, u.theme.accent); // the piece in the panel
		float star_w = e.favorite ? 34 : 0;
		u.text_in(&self.fonts.bold, e.title, { card.x + 22, card.y + 10, card.w - 40 - star_w, 28 }, 20, u.theme.text);
		String sub = song_sub(e, g.favorites);
		u.text_in(&self.fonts.regular, sub, { card.x + 22, card.y + 40, card.w - 40, 22 }, 15, u.theme.text_dim);
		// D389: the file it was imported from, small at the line's right end.
		float sub_w = self.fonts.regular.measure(sub, 15) + 20;
		String file = fit_file_name(&self.fonts.regular, e.original_name, 13, card.w - 40 - sub_w);
		if (file.len)
		{
			u.text_in(&self.fonts.regular, file, { card.x + 22 + sub_w, card.y + 40, card.w - 40 - sub_w, 22 }, 13,
			          u.theme.text_dim.fade(0.8f), 1);
		}
		if (e.favorite) u.text_in(&self.fonts.regular, "★", { card.right() - 18 - star_w, card.y + 10, star_w, 28 }, 20, u.theme.accent, 1);
		if (over && act)
		{
			if (at)
			{
				self.songs_play();
				self.r.pop_clip();
				return;
			}
			self.songs_select(e.hash, g.favorites);
		}
	}
	self.r.pop_clip();
	u.nav_ring(list_id, area, 12);
}

fn void App.draw_song_details(&self, gfx::Rect area)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	u.begin_panel(area);
	if (!e)
	{
		u.label(i18n::tr("songs.import_hint"), u.theme.text_dim);
		if (u.button(i18n::tr("menu.import"), 0, true)) self.open_file_browser();
		u.end_panel();
		return;
	}
	gfx::Rect more_button;
	if (ss.editing)
	{
		// D287: the title and composer as the player wants them.
		bool done;
		bool done2;
		u.label(i18n::tr("songs.title_field"), u.theme.text_dim, 14);
		u.text_input("##edit-title", &ss.edit_title, e.original_name, &done);
		u.label(i18n::tr("songs.composer_field"), u.theme.text_dim, 14);
		u.text_input("##edit-composer", &ss.edit_composer, i18n::tr("songs.unknown_composer"), &done2);
		u.begin_row(u.theme.widget_h);
		if (u.button(i18n::tr("songs.save"), 160, true) || done || done2)
		{
			u.end_row();
			self.songs_save_edit();
			u.end_panel();
			return;
		}
		if (u.button(i18n::tr("songs.cancel"), 0))
		{
			ss.editing = false;
			u.focus = 0;
		}
		u.end_row();
	}
	else
	{
		// D316: the title, the star and ⋯ (Edit, Remove) at its right.
		float icon = u.theme.widget_h;
		gfx::Rect head = u.next_rect(0, 34);
		u.text_in(&self.fonts.bold, e.title, { head.x, head.y, head.w - icon * 2 - 12, head.h }, 24, u.theme.text);
		gfx::Rect star = { head.right() - icon * 2 - 6, head.y + (head.h - icon) / 2, icon, icon };
		more_button = { head.right() - icon, star.y, icon, icon };
		if (self.icon_button(e.favorite ? "★##fav" : "☆##fav", star, e.favorite)) self.songs_toggle_favorite(); // D290
		if (self.icon_button("⋯##more", more_button, ss.more_open)) ss.more_open = !ss.more_open;
	}
	// One line: composer, bars, length, when played.
	int secs = (int)e.duration_s;
	String played = i18n::tr("songs.never_played");
	if (e.last_played > 0)
	{
		long ago = (long)time::now().to_seconds() - e.last_played;
		if (ago < 3600) { played = string::tformat(i18n::tr("songs.played_minutes"), math::max(ago / 60, 1L)); }
		else if (ago < 86400) { played = string::tformat(i18n::tr("songs.played_hours"), ago / 3600); }
		else { played = string::tformat(i18n::tr("songs.played_days"), ago / 86400); }
	}
	String meta = string::tformat(i18n::tr("songs.meta"), e.measures, secs / 60, secs % 60, played);
	if (e.composer.len) meta = string::tformat("%s  ·  %s", e.composer, meta);
	u.label(meta, u.theme.text_dim, 16);
	u.space(4);
	if (self.songs_loaded())
	{
		self.draw_song_stats();
		u.space(6);
		self.draw_song_setup(); // D240
	}
	else
	{
		gfx::Rect rest = u.next_rect(0, math::max(100.0f, u.layout().area.bottom() - u.layout().y));
		self.r.rounded_rect(rest, 10, u.theme.well);
		u.text_in(&self.fonts.regular, i18n::tr("songs.loading"), rest, 16, u.theme.text_dim, 0.5f);
	}
	u.end_panel();
	if (ss.more_open && !ss.editing) self.draw_more_menu(more_button);
}

<* A round icon button (★, ⋯): a circle when hovered or on. *>
fn bool App.icon_button(&self, String label, gfx::Rect r, bool on, float size = 22)
{
	Ui* u = &self.ui;
	ulong id = u.id(label);
	bool clicked = u.clickable(id, r, label);
	float hover = u.animate(id, u.mouse_over(r) ? 1 : 0);
	if (hover > 0.01f) self.r.circle(r.x + r.w / 2, r.y + r.h / 2, r.w / 2, u.theme.panel_hover.with_alpha(hover));
	u.text_in(&self.fonts.regular, ui::display_text(label), r, size, on ? u.theme.accent : u.theme.text, 0.5f);
	u.nav_ring(id, r, r.w / 2);
	return clicked;
}

<* D316: ⋯ — Edit and Remove (which asks first), under the button. *>
fn void App.draw_more_menu(&self, gfx::Rect button)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	float w = 200;
	float pad = 8;
	float row = u.theme.widget_h;
	gfx::Rect box = { button.right() - w, button.bottom() + 6, w, pad * 2 + row * 2 + u.theme.spacing };
	if (u.in.pressed && !u.mouse_over(box) && !u.mouse_over(button))
	{
		ss.more_open = false;
		return;
	}
	self.r.rounded_rect({ box.x - 1, box.y - 1, box.w + 2, box.h + 2 }, u.theme.radius + 1, u.theme.border);
	self.r.rounded_rect(box, u.theme.radius, u.theme.panel_hover.with_alpha(1));
	u.push_layout(box.shrink(pad));
	if (self.menu_row(string::tformat("%s##more-edit", i18n::tr("songs.edit")), false))
	{
		ss.more_open = false;
		self.songs_start_edit();
	}
	if (self.menu_row(string::tformat("%s##more-remove", i18n::tr("songs.remove")), false))
	{
		ss.more_open = false;
		ss.confirm_remove = true;
	}
	u.pop_layout();
}

<* D177: removing asks first. *>
fn void App.draw_remove_confirm(&self, float w, float h)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	if (!e)
	{
		ss.confirm_remove = false;
		return;
	}
	self.r.rect({ 0, 0, w, h }, u.theme.overlay);
	u.begin_panel(centred(w, h, 520, 230), i18n::tr("songs.remove_title"));
	u.label(string::tformat(i18n::tr("songs.remove_question"), e.title), u.theme.text);
	u.label(i18n::tr("songs.remove_note"), u.theme.text_dim, 15);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("songs.remove"), 160, true)) self.songs_remove();
	if (u.button(i18n::tr("songs.cancel"), 160)) ss.confirm_remove = false;
	u.end_row();
	u.end_panel();
}
