// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui_test;
import mtrain::ui, mtrain::gfx, glfw;

struct Harness
{
	Renderer r;
	GlyphAtlas atlas;
	Font font;
	Ui u;
}

fn void Harness.init(&self)
{
	gfx::headless = true;
	self.r.init()!!;
	self.atlas.init();
	self.font.load("Nunito-Regular", "resources/fonts/Nunito-Regular.ttf", &self.atlas)!!;
	self.u.init(&self.r, &self.font, &self.font, &self.font);
}

fn void Harness.destroy(&self)
{
	self.u.destroy();
	self.font.destroy();
	self.atlas.destroy();
	self.r.destroy();
}

<* Starts a frame with the mouse at (x, y); press/release are edge events for this frame. *>
fn Ui* Harness.begin(&self, float x, float y, bool press = false, bool release = false)
{
	UiInput* in = &self.u.in;
	in.mx = x;
	in.my = y;
	in.pressed = press;
	in.released = release;
	if (press) in.down = true;
	if (release) in.down = false;
	self.r.begin_frame(1280, 720, 1, gfx::rgba(0, 0, 0));
	self.u.begin_frame(0, 1.0f / 60);
	return &self.u;
}

fn void Harness.end(&self)
{
	self.u.end_frame();
	self.r.end_frame();
	UiInput* in = &self.u.in;
	in.char_count = 0;
	in.backspace = in.del = in.left = in.right = in.home = in.end = in.enter = in.escape = false;
}

fn void button_click_on_release() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	// Layout starts at (0,0), full width, widget height 40: a point at (100, 20) is inside the button.
	Ui* u = h.begin(100, 20, press: true);
	assert(!u.button("Play"), "no click on press");
	h.end();
	u = h.begin(100, 20, release: true);
	assert(u.button("Play"), "click on release over the button");
	h.end();
	// Press inside, release outside: no click.
	u = h.begin(100, 20, press: true);
	u.button("Play");
	h.end();
	u = h.begin(100, 300, release: true);
	assert(!u.button("Play"));
	h.end();
}

fn void toggle_flips() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	bool v = false;
	h.begin(50, 20, press: true).toggle("Metronome", &v);
	h.end();
	assert(h.begin(50, 20, release: true).toggle("Metronome", &v));
	h.end();
	assert(v);
}

fn void slider_drag_sets_value() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	float v = 0;
	// Compute the track geometry like the widget does (full width 1280).
	float label_w = 220;
	float track_x = label_w;
	float track_w = 1280 - label_w - 80 - 16;
	h.begin(track_x + track_w * 0.25f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v > 24.9f && v < 25.1f, "v = %f", v);
	h.begin(track_x + track_w * 2, 20).slider("Tempo", &v, 0, 100); // dragged past the end: clamped
	h.end();
	assert(v == 100);
	h.begin(0, 300, release: true).slider("Tempo", &v, 0, 100);
	h.end();
}

fn void text_input_editing() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	DString text;
	text.init(mem);
	defer text.free();
	// Click to focus.
	h.begin(100, 20, press: true).text_input("Name", &text);
	h.end();
	Ui* u = h.begin(100, 20, release: true);
	u.in.chars[0] = 'h';
	u.in.chars[1] = 0xE9; // é (two UTF-8 bytes)
	u.in.chars[2] = 'x';
	u.in.char_count = 3;
	assert(u.text_input("Name", &text));
	h.end();
	assert(text.str_view() == "héx");
	u = h.begin(500, 500);
	u.in.backspace = true;
	u.text_input("Name", &text);
	h.end();
	assert(text.str_view() == "hé");
	u = h.begin(500, 500);
	u.in.left = true;
	u.text_input("Name", &text);
	h.end();
	u = h.begin(500, 500);
	u.in.backspace = true; // removes "h", caret was before "é"
	u.text_input("Name", &text);
	h.end();
	assert(text.str_view() == "é", "got %s", text.str_view());
	// Clicking elsewhere drops focus; typing then does nothing.
	h.begin(600, 600, press: true).text_input("Name", &text);
	h.end();
	u = h.begin(600, 600, release: true);
	u.in.chars[0] = 'z';
	u.in.char_count = 1;
	assert(!u.text_input("Name", &text));
	h.end();
	assert(text.str_view() == "é");
}

fn void events_are_scaled_to_logical_units() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	InputEvent[4] evs = {
		{ .kind = MOUSE_BUTTON, .key = glfw::MOUSE_BUTTON_LEFT, .action = (int)glfw::PRESS, .x = 200, .y = 100 },
		{ .kind = CHAR, .codepoint = 'a' },
		{ .kind = KEY, .key = glfw::KEY_BACKSPACE, .action = (int)glfw::REPEAT },
		{ .kind = SCROLL, .y = -2 },
	};
	h.u.feed_events(&evs, 2.0f, 200, 100);
	UiInput* in = &h.u.in;
	assert(in.mx == 100 && in.my == 50);
	assert(in.pressed && in.down && !in.released);
	assert(in.char_count == 1 && in.chars[0] == 'a');
	assert(in.backspace);
	assert(in.scroll == -2);
	InputEvent[1] up = { { .kind = MOUSE_BUTTON, .key = glfw::MOUSE_BUTTON_LEFT, .action = (int)glfw::RELEASE, .x = 200, .y = 100 } };
	h.u.feed_events(&up, 2.0f, 200, 100);
	assert(!in.pressed && !in.down && in.released && in.char_count == 0 && !in.backspace);
}

fn void layout_rows_and_columns() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	Ui* u = h.begin(0, 0);
	u.push_layout(gfx::rect(10, 20, 300, 400));
	gfx::Rect a = u.next_rect(0, 30);
	gfx::Rect b = u.next_rect(100, 30);
	assert(a.x == 10 && a.y == 20 && a.w == 300);
	assert(b.y == 20 + 30 + u.theme.spacing && b.w == 100);
	u.begin_row(40);
	gfx::Rect c = u.next_rect(50, 40);
	gfx::Rect d = u.next_rect(0, 40);
	u.end_row();
	assert(c.x == 10 && d.x == 10 + 50 + u.theme.spacing);
	assert(d.w == 300 - 50 - u.theme.spacing, "remaining width");
	gfx::Rect e = u.next_rect(0, 10);
	assert(e.y == c.y + 40 + u.theme.spacing, "row advanced the cursor");
	u.pop_layout();
	h.end();
	assert(ui::display_text("Play##3") == "Play" && ui::display_text("Stop") == "Stop");
	assert(u.id("a##1") != u.id("a##2"));
}
