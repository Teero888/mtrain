// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui_test;
import mtrain::ui, mtrain::gfx, std::math;

// The field sits at the top of the full-width layout: r = {0, 0, 1280, 40}, text starts at x = 12.
const float TEXT_X = 12;

<* x of the character boundary after prefix. *>
fn float Harness.x_after(&self, String prefix) => TEXT_X + self.font.measure(prefix, self.u.theme.text_size);

<* Focuses the field by clicking far right (caret at the end) and releases. *>
fn void Harness.focus_field(&self, DString* text, String label = "Name")
{
	self.begin(1200, 20, press: true).text_input(label, text);
	self.end();
	self.begin(1200, 20, release: true).text_input(label, text);
	self.end();
}

<* One frame with the given keys queued. *>
fn bool Harness.keys(&self, DString* text, int[] keys, int mods = 0, String label = "Name")
{
	Ui* u = self.begin(1200, 300);
	foreach (k : keys) self.key(k, mods);
	bool changed = u.text_input(label, text);
	self.end();
	return changed;
}

fn String Harness.selection(&self, DString* text)
{
	TextEdit* e = &self.u.edit;
	return text.str_view()[e.sel_start():e.sel_end() - e.sel_start()];
}

fn void keyboard_selection_clipboard_undo() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	text.append("hello world");
	h.focus_field(&text);
	h.keys(&text, { gfx::KEY_LEFT, gfx::KEY_LEFT, gfx::KEY_LEFT, gfx::KEY_LEFT, gfx::KEY_LEFT }, gfx::MOD_SHIFT);
	assert(h.selection(&text) == "world", "got '%s'", h.selection(&text));
	Ui* u = h.begin(1200, 300);
	h.type("there");
	u.text_input("Name", &text);
	h.end();
	assert(text.str_view() == "hello there", "typing replaces the selection");
	h.keys(&text, { gfx::KEY_A, gfx::KEY_C }, gfx::MOD_CONTROL);
	assert(h.u.get_clipboard(false) == "hello there");
	assert(h.u.get_clipboard(true) == "hello there", "Ctrl+A also sets the primary selection");
	h.keys(&text, { gfx::KEY_END });
	assert(!h.u.edit.has_selection(), "End collapses the selection");
	h.keys(&text, { gfx::KEY_V }, gfx::MOD_CONTROL);
	assert(text.str_view() == "hello therehello there");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "hello there", "undo the paste: %s", text.str_view());
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "hello world", "undo the typing burst: %s", text.str_view());
	assert(h.selection(&text) == "world", "undo restores the selection");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL | gfx::MOD_SHIFT);
	assert(text.str_view() == "hello there");
	h.keys(&text, { gfx::KEY_Y }, gfx::MOD_CONTROL);
	assert(text.str_view() == "hello therehello there");
	h.keys(&text, { gfx::KEY_Y }, gfx::MOD_CONTROL);
	assert(text.str_view() == "hello therehello there", "nothing left to redo");
	// Ctrl+X cuts, Shift+Insert pastes, Shift+Delete cuts, Ctrl+Insert copies.
	h.keys(&text, { gfx::KEY_A, gfx::KEY_X }, gfx::MOD_CONTROL);
	assert(text.len() == 0 && h.u.get_clipboard(false) == "hello therehello there");
	h.keys(&text, { gfx::KEY_INSERT }, gfx::MOD_SHIFT);
	assert(text.str_view() == "hello therehello there");
	h.keys(&text, { gfx::KEY_HOME, gfx::KEY_RIGHT });
	h.keys(&text, { gfx::KEY_RIGHT }, gfx::MOD_SHIFT);
	h.keys(&text, { gfx::KEY_INSERT }, gfx::MOD_CONTROL);
	assert(h.u.get_clipboard(false) == "e");
	h.keys(&text, { gfx::KEY_DELETE }, gfx::MOD_SHIFT);
	assert(text.str_view() == "hllo therehello there");
}

fn void word_moves_and_deletes() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	text.append("/home/teero/midi file.mid");
	h.focus_field(&text);
	h.keys(&text, { gfx::KEY_HOME });
	h.keys(&text, { gfx::KEY_RIGHT }, gfx::MOD_CONTROL);
	assert(h.u.edit.caret == 5, "after 'home': %d", h.u.edit.caret);
	h.keys(&text, { gfx::KEY_RIGHT }, gfx::MOD_CONTROL);
	assert(h.u.edit.caret == 11);
	h.keys(&text, { gfx::KEY_RIGHT }, gfx::MOD_CONTROL | gfx::MOD_SHIFT);
	assert(h.selection(&text) == "/midi");
	h.keys(&text, { gfx::KEY_END });
	h.keys(&text, { gfx::KEY_BACKSPACE }, gfx::MOD_CONTROL);
	assert(text.str_view() == "/home/teero/midi file.", "got %s", text.str_view());
	h.keys(&text, { gfx::KEY_LEFT }, gfx::MOD_CONTROL);
	assert(h.u.edit.caret == 17);
	h.keys(&text, { gfx::KEY_DELETE }, gfx::MOD_CONTROL);
	assert(text.str_view() == "/home/teero/midi .", "got %s", text.str_view());
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "/home/teero/midi file.", "word deletes are separate undo steps");
}

fn void undo_groups_by_typing_bursts() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	h.focus_field(&text);
	foreach (s : (String[*]){ "a", "b", "c" })
	{
		Ui* u = h.begin(1200, 300);
		h.type(s);
		u.text_input("Name", &text);
		h.end();
	}
	h.time += 2; // a pause ends the burst
	Ui* u = h.begin(1200, 300);
	h.type("d");
	u.text_input("Name", &text);
	h.end();
	h.keys(&text, { gfx::KEY_BACKSPACE }); // deleting starts its own step
	assert(text.str_view() == "abc");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "abcd");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "abc");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "", "abc was one step");
	// The program replacing the text drops the history (undo must not resurrect old text).
	h.keys(&text, { gfx::KEY_Y }, gfx::MOD_CONTROL);
	assert(text.str_view() == "abc");
	text.clear();
	text.append("replaced");
	h.keys(&text, { gfx::KEY_Z }, gfx::MOD_CONTROL);
	assert(text.str_view() == "replaced");
}

fn void mouse_selection() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	text.append("alpha beta gamma");
	// Press before "beta", drag to after it, release.
	h.begin(h.x_after("alpha "), 20, press: true).text_input("Name", &text);
	h.end();
	assert(h.u.focus != 0 && h.u.edit.caret == 6 && !h.u.edit.has_selection());
	h.begin(h.x_after("alpha beta"), 20).text_input("Name", &text);
	h.end();
	assert(h.selection(&text) == "beta");
	assert(h.u.get_clipboard(true) == "", "primary selection waits for the release");
	h.begin(h.x_after("alpha beta"), 20, release: true).text_input("Name", &text);
	h.end();
	assert(h.u.get_clipboard(true) == "beta", "X11 primary selection");
	// Shift+click extends from the anchor.
	h.begin(1200, 20, press: true, mods: gfx::MOD_SHIFT).text_input("Name", &text);
	h.end();
	h.begin(1200, 20, release: true).text_input("Name", &text);
	h.end();
	assert(h.selection(&text) == "beta gamma");
	// Double-click selects a word, triple-click everything.
	h.begin(h.x_after("alpha beta ga"), 20, press: true, clicks: 2).text_input("Name", &text);
	h.end();
	h.begin(h.x_after("alpha beta ga"), 20, release: true).text_input("Name", &text);
	h.end();
	assert(h.selection(&text) == "gamma", "got '%s'", h.selection(&text));
	h.begin(h.x_after("alpha beta ga"), 20, press: true, clicks: 3).text_input("Name", &text);
	h.end();
	h.begin(h.x_after("alpha beta ga"), 20, release: true).text_input("Name", &text);
	h.end();
	assert(h.selection(&text) == "alpha beta gamma");
	// Middle click pastes the primary selection at the mouse.
	h.u.set_clipboard(true, "X");
	Ui* u = h.begin(h.x_after("alpha"), 20);
	u.in.middle_pressed = true;
	assert(u.text_input("Name", &text));
	h.end();
	assert(text.str_view() == "alphaX beta gamma", "got %s", text.str_view());
}

fn void paste_is_single_line_and_enter_submits() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	h.focus_field(&text);
	h.u.set_clipboard(false, "a\nb\tc\x01\n");
	h.keys(&text, { gfx::KEY_V }, gfx::MOD_CONTROL);
	assert(text.str_view() == "a b c", "got '%s'", text.str_view());
	bool submitted;
	Ui* u = h.begin(1200, 300);
	h.key(gfx::KEY_ENTER);
	u.text_input("Name", &text, "", &submitted, keep_focus: true);
	h.end();
	assert(submitted && h.u.focus != 0, "keep_focus fields stay focused after Enter");
	u = h.begin(1200, 300);
	h.key(gfx::KEY_KP_ENTER);
	u.text_input("Name", &text, "", &submitted);
	h.end();
	assert(submitted && h.u.focus == 0);
	// focus_text(select_all) focuses and selects without a click.
	h.u.focus_text("Name", true);
	h.begin(1200, 300).text_input("Name", &text);
	h.end();
	assert(h.u.focus != 0 && h.selection(&text) == "a b c");
}

fn void long_text_scrolls_to_the_caret() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	for (int i = 0; i < 30; i++) text.append("a long path segment/");
	h.focus_field(&text);
	assert(h.u.edit.scroll_x == 0 && h.u.edit.caret < text.len(), "the click put the caret where it was clicked");
	h.keys(&text, { gfx::KEY_END });
	assert(h.u.edit.scroll_x > 0, "caret at the end is visible");
	float end_scroll = h.u.edit.scroll_x;
	h.keys(&text, { gfx::KEY_HOME });
	assert(h.u.edit.scroll_x == 0);
	h.keys(&text, { gfx::KEY_END });
	assert(h.u.edit.scroll_x == end_scroll);
	// Clicking places the caret in the scrolled text: the field's left edge is end_scroll into the text.
	h.begin(TEXT_X + 1, 20, press: true).text_input("Name", &text);
	h.end();
	h.begin(TEXT_X + 1, 20, release: true).text_input("Name", &text);
	h.end();
	float caret_x = h.font.measure(text.str_view()[:h.u.edit.caret], h.u.theme.text_size);
	assert(math::abs(caret_x - end_scroll) < 15, "caret %f vs scroll %f", caret_x, end_scroll);
}

fn void keyboard_only_for_chosen_fields() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	// A field that is given the focus by the screen (song select's search) holds the keys but wants no keyboard.
	h.u.focus = h.u.id("Search");
	h.begin(600, 600).text_input("Search", &text);
	h.end();
	assert(h.u.focus == h.u.id("Search") && !h.u.wants_keyboard());
	// Tapping it does.
	h.begin(20, 20, press: true).text_input("Search", &text);
	h.end();
	h.begin(20, 20, release: true).text_input("Search", &text);
	h.end();
	assert(h.u.wants_keyboard());
	// A tap elsewhere puts it away, even when the screen gives the field the focus again.
	h.begin(600, 600, press: true).text_input("Search", &text);
	h.end();
	h.u.focus = h.u.id("Search");
	h.begin(600, 600, release: true).text_input("Search", &text);
	h.end();
	assert(!h.u.wants_keyboard());
	// focus_text (e.g. renaming a profile) counts as chosen.
	h.u.focus_text("Search");
	h.begin(600, 600).text_input("Search", &text);
	h.end();
	assert(h.u.wants_keyboard());
}
