// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui_test;
import mtrain::ui, mtrain::gfx, glfw, std::math;

<* Buttons One and Two, a full-width toggle, then a row of buttons L M R. Returns a bit per clicked button. *>
fn int draw_stack(Ui* u, bool* toggle)
{
	int clicked = 0;
	if (u.button("One")) clicked |= 1;
	if (u.button("Two")) clicked |= 2;
	u.toggle("Switch", toggle);
	u.begin_row(40);
	if (u.button("L")) clicked |= 4;
	if (u.button("M")) clicked |= 8;
	if (u.button("R")) clicked |= 16;
	u.end_row();
	return clicked;
}

<* One frame of draw_stack after posting a navigation request / confirm (as the app does before drawing). *>
fn int Harness.stack_frame(&self, bool* toggle, NavDir d = NONE, bool confirm = false, float mx = 2000, float my = 2000,
                           bool press = false)
{
	if (d != NONE) self.u.nav(d);
	if (confirm) self.u.nav_confirm();
	Ui* u = self.begin(mx, my, press: press);
	int clicked = draw_stack(u, toggle);
	self.end();
	return clicked;
}

fn bool Harness.focused(&self, String label) => self.u.nav_focus == self.u.id(label);

fn void navigate_by_direction_and_order() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	bool t;
	h.stack_frame(&t);
	assert(!h.u.nav_visible && h.u.nav_items.len() == 6);
	h.stack_frame(&t, DOWN);
	assert(h.focused("One") && h.u.nav_visible, "the first key press focuses the first widget");
	h.stack_frame(&t, DOWN);
	assert(h.focused("Two"));
	h.stack_frame(&t, DOWN);
	assert(h.focused("Switch"));
	h.stack_frame(&t, DOWN);
	assert(h.focused("L"), "from a wide widget down into a row: the aligned one");
	h.stack_frame(&t, RIGHT);
	assert(h.focused("M"));
	h.stack_frame(&t, RIGHT);
	h.stack_frame(&t, RIGHT);
	assert(h.focused("R"), "no wrap at the edge");
	h.stack_frame(&t, UP);
	assert(h.focused("Switch"));
	h.stack_frame(&t, PREV);
	assert(h.focused("Two"));
	h.stack_frame(&t, PREV);
	h.stack_frame(&t, PREV);
	assert(h.focused("R"), "Shift+Tab wraps around");
	h.stack_frame(&t, NEXT);
	assert(h.focused("One"), "Tab wraps around");
}

fn void confirm_activates_and_mouse_hides_the_ring() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	bool t = false;
	h.stack_frame(&t);
	assert(h.stack_frame(&t, confirm: true) == 0 && h.focused("One"), "confirm with nothing focused only shows the focus");
	assert(h.stack_frame(&t, confirm: true) == 1, "Enter clicks the focused button");
	h.stack_frame(&t, DOWN);
	h.stack_frame(&t, DOWN);
	h.stack_frame(&t, confirm: true);
	assert(t, "and flips a switch");
	// A click moves the keyboard focus to the clicked widget and hides the ring (D103).
	h.stack_frame(&t, mx: 100, my: 60, press: true); // "Two" is at y 48..88
	assert(h.focused("Two") && !h.u.nav_visible);
	h.begin(100, 60, release: true);
	draw_stack(&h.u, &t);
	h.end();
	h.stack_frame(&t, DOWN);
	assert(h.focused("Switch") && h.u.nav_visible, "keys continue from the clicked widget");
	// A label can change without losing the focus with "###".
	assert(h.u.id("Import###x") == h.u.id("Import 3 files###x") && h.u.id("a##x") != h.u.id("b##x"));
}

fn void slider_takes_left_right() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	float v = 0.5f;
	for (int i = 0; i < 6; i++)
	{
		NavDir d = i == 0 ? DOWN : (i < 3 ? RIGHT : LEFT);
		h.u.nav(d);
		Ui* u = h.begin(2000, 2000);
		u.slider("Tempo", &v, 0, 1);
		u.button("Below");
		h.end();
	}
	assert(math::abs(v - 0.49f) < 1e-4f, "2 right, 3 left in 1 %% steps: %f", v);
	v = 0.733f;
	h.u.nav(RIGHT);
	Ui* u = h.begin(2000, 2000);
	u.slider("Tempo", &v, 0, 1, step: 0.05f);
	u.button("Below");
	h.end();
	assert(math::abs(v - 0.75f) < 1e-4f, "to the next grid value: %f", v);
	h.u.nav(DOWN);
	u = h.begin(2000, 2000);
	u.slider("Tempo", &v, 0, 1);
	u.button("Below");
	h.end();
	assert(h.focused("Below") && math::abs(v - 0.75f) < 1e-4f, "up/down leave the slider");
}

fn void text_field_enter_to_edit() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	bool submitted;
	// Frame helper: Before / Name / After.
	for (int i = 0; i < 2; i++)
	{
		h.u.nav(DOWN);
		Ui* u = h.begin(2000, 2000);
		h.type("j"); // in the app "j" is the navigate-down binding; the field must not take it
		u.button("Before");
		u.text_input("Name", &text, "", &submitted);
		u.button("After");
		h.end();
	}
	assert(h.focused("Name") && h.u.focus == 0 && text.len() == 0, "D101: moving onto a field only highlights it");
	h.u.nav_confirm();
	Ui* u = h.begin(2000, 2000);
	h.key(glfw::KEY_ENTER); // the key that fired confirm is still in this frame's input
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	assert(h.u.focus == h.u.id("Name") && !submitted && text.len() == 0, "Enter starts editing, nothing else");
	u = h.begin(2000, 2000);
	h.type("hj");
	h.key(glfw::KEY_B, glfw::MOD_CONTROL);  // Emacs: caret left
	h.type("x");
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	assert(text.str_view() == "hxj", "letters type while editing: %s", text.str_view());
	u = h.begin(2000, 2000);
	h.key(glfw::KEY_TAB);
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	assert(h.u.focus == 0 && h.focused("After"), "Tab stops editing and moves on");
	h.u.nav(PREV);
	u = h.begin(2000, 2000);
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	h.u.nav_confirm();
	u = h.begin(2000, 2000);
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	u = h.begin(2000, 2000);
	h.key(glfw::KEY_ESCAPE);
	u.button("Before");
	u.text_input("Name", &text, "", &submitted);
	u.button("After");
	h.end();
	assert(h.u.focus == 0 && h.focused("Name"), "Esc stops editing; the focus stays");
}

fn void navigation_scrolls_into_view() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	for (int f = 0; f < 8; f++)
	{
		if (f > 0) h.u.nav(DOWN);
		Ui* u = h.begin(2000, 2000);
		u.begin_scroll("list", AREA);
		for (int i = 0; i < 20; i++) u.button(string::tformat("Row %d", i));
		u.end_scroll(AREA);
		h.end();
	}
	assert(h.focused("Row 6"));
	ScrollState* st = h.list_state();
	float bottom = ui::SCROLL_PAD + 6 * (40 + h.u.theme.spacing) + 40;
	assert(st.target >= bottom - AREA.h && st.target < bottom, "row 6 scrolled into view: %f", st.target);
	// A scroll area without focusable content is itself a stop that scrolls with up/down.
	Harness h2;
	h2.init();
	defer h2.destroy();
	for (int f = 0; f < 4; f++)
	{
		if (f > 0) h2.u.nav(DOWN);
		Ui* u = h2.begin(2000, 2000);
		u.begin_scroll("log", AREA);
		for (int i = 0; i < 40; i++) u.label("event");
		u.end_scroll(AREA);
		h2.end();
	}
	ScrollState* log = h2.u.scroll_state(h2.u.id("log"));
	assert(h2.u.nav_focus == h2.u.id("log") && log.target == 2 * ui::WHEEL_STEP, "target %f", log.target);
}

fn void widgets_under_a_modal_are_skipped() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.u.nav(DOWN);
	Ui* u = h.begin(2000, 2000);
	UiInput saved = u.suspend_input();
	u.button("Below the modal");
	u.resume_input(saved);
	u.button("In the modal");
	h.end();
	assert(h.u.nav_items.len() == 1 && h.focused("In the modal"));
}

fn void focus_ring_fits_inside_scroll_areas() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	// The ring reaches 7 units outside its widget (6 + anti-aliasing): the first row must leave that much room
	// to the area's clip on the left, top and right.
	Ui* u = h.begin(2000, 2000);
	u.begin_scroll("list", AREA);
	gfx::Rect row = u.next_rect(0, 40);
	u.end_scroll(AREA);
	h.end();
	assert(row.x - AREA.x >= 7 && row.y - AREA.y >= 7 && AREA.right() - row.right() >= 7);
}

fn bool Harness.search_feed(&self, InputEvent ev) => self.u.search_feed(&ev);

fn bool Harness.search_char(&self, String s)
{
	bool all = true;
	foreach (c : s) all &= self.search_feed({ .kind = CHAR, .codepoint = c });
	return all;
}

fn bool Harness.search_key(&self, int key, int mods = 0) => self.search_feed({ .kind = KEY, .key = key, .action = (int)glfw::PRESS, .mods = mods });

fn int Harness.words_frame(&self)
{
	int clicked = 0;
	Ui* u = self.begin(2000, 2000);
	foreach (i, w : (String[*]){ "Alpha", "Beta", "Gamma", "Alphabet" })
	{
		if (u.button(w)) clicked |= 1 << i;
	}
	self.end();
	return clicked;
}

fn void incremental_search() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.words_frame();
	h.u.search_again(true); // Ctrl+S
	assert(h.u.search_active && h.u.focus == ui::SEARCH_FOCUS, "keys go to the search, not to bindings");
	assert(h.search_char("al"));
	h.words_frame();
	assert(h.focused("Alpha") && !h.u.search_failed);
	assert(h.search_key(glfw::KEY_S, glfw::MOD_CONTROL));
	h.words_frame();
	assert(h.focused("Alphabet"), "Ctrl+S: next match");
	h.search_key(glfw::KEY_S, glfw::MOD_CONTROL);
	h.words_frame();
	assert(h.focused("Alpha"), "wraps around");
	h.search_key(glfw::KEY_R, glfw::MOD_CONTROL);
	h.words_frame();
	assert(h.focused("Alphabet"), "Ctrl+R: previous match");
	h.search_char("x");
	h.words_frame();
	assert(h.u.search_failed && h.focused("Alphabet"), "failing search keeps the focus");
	assert(h.search_key(glfw::KEY_BACKSPACE));
	h.words_frame();
	assert(!h.u.search_failed && h.focused("Alphabet"), "the current match still matches");
	assert(h.search_key(glfw::KEY_A), "printable keys belong to the search (their character follows)");
	assert(h.search_key(glfw::KEY_ENTER));
	assert(!h.u.search_active && h.u.focus == 0);
	assert(h.words_frame() == 8, "Enter activates the match");
	// An empty search repeats the last one; Esc ends; other keys end it and pass on.
	h.u.search_again(true);
	h.search_key(glfw::KEY_S, glfw::MOD_CONTROL);
	assert(h.u.search_text.str_view() == "al");
	h.words_frame();
	assert(h.search_key(glfw::KEY_ESCAPE) && !h.u.search_active);
	h.u.search_again(false);
	assert(!h.search_key(glfw::KEY_DOWN) && !h.u.search_active, "an arrow ends the search and is not eaten");
	// Searching for "gam" backwards from Alphabet.
	h.u.search_again(false);
	h.search_char("gam");
	h.words_frame();
	assert(h.focused("Gamma"));
	// A widget can claim the search (the file browser searches its own entries).
	h.search_key(glfw::KEY_S, glfw::MOD_CONTROL);
	Ui* u = h.begin(2000, 2000);
	u.claim_search();
	u.button("Gamma");
	u.button("Gamma two");
	h.end();
	assert(h.focused("Gamma"), "claimed: the generic search does not move the focus");
}
