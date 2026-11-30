// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui_test;
import mtrain::ui, mtrain::gfx, std::math;

struct Harness
{
	double time;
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

<* Starts a frame with the mouse at (x, y); press/release are edge events for this frame. Time advances 1/60 s per frame. *>
fn Ui* Harness.begin(&self, float x, float y, bool press = false, bool release = false, int clicks = 1, int mods = 0)
{
	UiInput* in = &self.u.in;
	in.mx = x;
	in.my = y;
	in.pressed = press;
	in.released = release;
	in.clicks = press ? clicks : 0;
	in.press_mods = mods;
	in.mods = mods;
	if (press) in.down = true;
	if (release) in.down = false;
	self.time += 1.0 / 60;
	self.r.begin_frame(1280, 720, 1, gfx::rgba(0, 0, 0));
	self.u.begin_frame(self.time, 1.0f / 60);
	return &self.u;
}

fn void Harness.end(&self)
{
	self.u.end_frame();
	self.r.end_frame();
	UiInput* in = &self.u.in;
	in.key_count = 0;
	in.scroll = 0;
	in.middle_pressed = false;
	in.clicks = 0;
}

<* Queues a key press for the current frame. *>
fn void Harness.key(&self, int key, int mods = 0)
{
	UiInput* in = &self.u.in;
	in.keys[in.key_count++] = { .key = key, .mods = mods };
}

<* Queues typed characters for the current frame. *>
fn void Harness.type(&self, String s)
{
	UiInput* in = &self.u.in;
	for (sz i = 0; i < s.len;)
	{
		in.keys[in.key_count++] = { .codepoint = gfx::next_codepoint(s, &i) };
	}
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
	float track_w = 1280 - label_w - 100 - 16;
	h.begin(track_x + track_w * 0.25f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v > 24.9f && v < 25.1f, "v = %f", v);
	h.begin(track_x + track_w * 2, 20).slider("Tempo", &v, 0, 100); // dragged past the end: clamped
	h.end();
	assert(v == 100);
	h.begin(track_x + track_w * 0.5f, 20).slider("Tempo", &v, 0, 100); // and back: the knob is under the mouse again
	h.end();
	assert(v > 49.9f && v < 50.1f, "v = %f", v);
	h.begin(0, 300, release: true).slider("Tempo", &v, 0, 100);
	h.end();
}

// Touch: a finger landing on a slider doesn't move it (it may be scrolling the list): only a tap or a sideways drag does.
fn void touch_slider_waits_for_a_tap_or_sideways_drag() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.u.touch = true;
	float v = 0;
	float track_x = 220;
	float track_w = 1280 - 220 - 100 - 16;
	h.begin(track_x + track_w * 0.25f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v == 0, "a press alone changes nothing: %f", v);
	h.begin(track_x + track_w * 0.25f, 20, release: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v > 24.9f && v < 25.1f, "a tap sets it: %f", v);
	// A sideways drag sets it to where the finger is.
	h.begin(track_x + track_w * 0.5f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	h.begin(track_x + track_w * 0.8f, 22).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v > 79.9f && v < 80.1f, "dragged: %f", v);
	h.begin(track_x + track_w * 0.8f, 22, release: true).slider("Tempo", &v, 0, 100);
	h.end();
	// The list took the press (touch_scroll makes itself active): the slider keeps its value.
	h.begin(track_x + track_w * 0.1f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	h.u.active = 1;
	h.begin(track_x + track_w * 0.1f, 300).slider("Tempo", &v, 0, 100);
	h.end();
	h.begin(track_x + track_w * 0.1f, 300, release: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v > 79.9f && v < 80.1f, "a scroll that started on it leaves it alone: %f", v);
}

fn void slider_shift_drags_slower() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	float v = 50;
	float x0 = 220;
	float w = 1280 - 220 - 100 - 16;
	// D95: Shift+click does not jump; Shift-dragging half the track moves a tenth of that.
	h.begin(x0 + w * 0.25f, 20, press: true, mods: gfx::MOD_SHIFT).slider("Tempo", &v, 0, 100);
	h.end();
	assert(v == 50, "no jump on Shift+click: %f", v);
	h.begin(x0 + w * 0.75f, 20, mods: gfx::MOD_SHIFT).slider("Tempo", &v, 0, 100);
	h.end();
	assert(math::abs(v - 55) < 0.01f, "v = %f", v);
	// Shift released mid-drag: full speed from here, no jump.
	h.begin(x0 + w * 0.85f, 20).slider("Tempo", &v, 0, 100);
	h.end();
	assert(math::abs(v - 65) < 0.01f, "v = %f", v);
	// Shift pressed again mid-drag.
	h.begin(x0 + w * 0.35f, 20, mods: gfx::MOD_SHIFT).slider("Tempo", &v, 0, 100);
	h.end();
	assert(math::abs(v - 60) < 0.01f, "v = %f", v);
	h.begin(x0 + w * 0.35f, 20, release: true).slider("Tempo", &v, 0, 100);
	h.end();
	// A plain click still jumps to the mouse.
	h.begin(x0 + w * 0.1f, 20, press: true).slider("Tempo", &v, 0, 100);
	h.end();
	assert(math::abs(v - 10) < 0.01f, "v = %f", v);
}

fn void modifier_state_is_tracked() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	UiInput* in = &h.u.in;
	// X11 reports a Shift press without Shift in its own mods, and its release with it.
	InputEvent[1] e1 = { { .kind = KEY, .key = gfx::KEY_LEFT_SHIFT, .action = (int)gfx::PRESS } };
	h.u.feed_events(&e1, 1, 0, 0);
	assert(in.mods == gfx::MOD_SHIFT && h.u.fine_drag());
	InputEvent[2] e2 = {
		{ .kind = KEY, .key = gfx::KEY_RIGHT_SHIFT, .action = (int)gfx::PRESS, .mods = gfx::MOD_SHIFT },
		{ .kind = KEY, .key = gfx::KEY_LEFT_SHIFT, .action = (int)gfx::RELEASE, .mods = gfx::MOD_SHIFT },
	};
	h.u.feed_events(&e2, 1, 0, 0);
	assert(in.mods == gfx::MOD_SHIFT, "right Shift still held");
	InputEvent[1] e3 = { { .kind = KEY, .key = gfx::KEY_RIGHT_SHIFT, .action = (int)gfx::RELEASE, .mods = gfx::MOD_SHIFT } };
	h.u.feed_events(&e3, 1, 0, 0);
	assert(in.mods == 0);
	assert(in.key_count == 0, "modifier releases are not key presses");
	h.u.feed_events({}, 1, 0, 0);
	assert(in.mods == 0, "state persists across frames without events");
	// Other events carry the true state and resync it (e.g. a release missed while unfocused).
	InputEvent[1] e4 = { { .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::PRESS, .mods = gfx::MOD_CONTROL } };
	h.u.feed_events(&e4, 1, 0, 0);
	assert(in.mods == gfx::MOD_CONTROL);
	InputEvent[1] e5 = { { .kind = KEY, .key = gfx::KEY_A, .action = (int)gfx::PRESS } };
	h.u.feed_events(&e5, 1, 0, 0);
	assert(in.mods == 0);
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
	h.type("héx"); // é is two UTF-8 bytes
	assert(u.text_input("Name", &text));
	h.end();
	assert(text.str_view() == "héx");
	u = h.begin(500, 500);
	h.key(gfx::KEY_BACKSPACE);
	u.text_input("Name", &text);
	h.end();
	assert(text.str_view() == "hé");
	u = h.begin(500, 500);
	h.key(gfx::KEY_LEFT);
	h.key(gfx::KEY_BACKSPACE); // removes "h", caret was before "é"
	u.text_input("Name", &text);
	h.end();
	assert(text.str_view() == "é", "got %s", text.str_view());
	// Clicking elsewhere drops focus; typing then does nothing.
	h.begin(600, 600, press: true).text_input("Name", &text);
	h.end();
	u = h.begin(600, 600, release: true);
	h.type("z");
	assert(!u.text_input("Name", &text));
	h.end();
	assert(text.str_view() == "é");
}

fn void events_are_scaled_to_logical_units() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	InputEvent[5] evs = {
		{ .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::PRESS, .mods = gfx::MOD_SHIFT, .x = 200, .y = 100, .time = 1.0 },
		{ .kind = CHAR, .codepoint = 'a' },
		{ .kind = KEY, .key = gfx::KEY_BACKSPACE, .action = (int)gfx::REPEAT, .mods = gfx::MOD_CONTROL | 0x10 /* caps lock */ },
		{ .kind = SCROLL, .y = -2 },
		{ .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_MIDDLE, .action = (int)gfx::PRESS, .x = 200, .y = 100 },
	};
	h.u.feed_events(&evs, 2.0f, 200, 100);
	UiInput* in = &h.u.in;
	assert(in.mx == 100 && in.my == 50);
	assert(in.pressed && in.down && !in.released);
	assert(in.press_mods == gfx::MOD_SHIFT && in.clicks == 1);
	assert(in.key_count == 2 && in.keys[0].key == 0 && in.keys[0].codepoint == 'a', "chars and keys keep their order");
	assert(in.keys[1].key == gfx::KEY_BACKSPACE && in.keys[1].mods == gfx::MOD_CONTROL, "lock bits are masked");
	assert(h.u.key_pressed(gfx::KEY_BACKSPACE, gfx::MOD_CONTROL) && !h.u.key_pressed(gfx::KEY_BACKSPACE));
	assert(in.scroll == -2);
	assert(in.middle_pressed);
	InputEvent[1] up = { { .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::RELEASE, .x = 200, .y = 100 } };
	h.u.feed_events(&up, 2.0f, 200, 100);
	assert(!in.pressed && !in.down && in.released && in.key_count == 0 && !in.middle_pressed);
}

fn void double_and_triple_clicks() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	InputEvent press = { .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::PRESS, .x = 10, .y = 10 };
	int[5] expect = { 1, 2, 3, 1, 2 };
	foreach (i, want : expect)
	{
		press.time = 5.0 + i * 0.2;
		InputEvent[1] evs = { press };
		h.u.feed_events(&evs, 1, 10, 10);
		assert(h.u.in.clicks == want, "click %d: %d", i, h.u.in.clicks);
	}
	// Too slow, or too far away: a new single click.
	press.time = 10.0;
	InputEvent[1] slow = { press };
	h.u.feed_events(&slow, 1, 10, 10);
	assert(h.u.in.clicks == 1);
	press.time = 10.1;
	press.x = 40;
	InputEvent[1] far = { press };
	h.u.feed_events(&far, 1, 40, 10);
	assert(h.u.in.clicks == 1);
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

<* One frame from real input events at time t (seconds), with a button at the top left; returns whether it clicked. *>
fn bool Harness.event_frame(&self, InputEvent[] evs, double t, float x, float y)
{
	self.u.feed_events(evs, 1, x, y);
	self.r.begin_frame(1280, 720, 1, gfx::rgba(0, 0, 0));
	self.u.begin_frame(t, 1.0f / 60);
	self.u.push_layout({ 0, 0, 300, 300 });
	bool clicked = self.u.button("Hold me");
	self.u.pop_layout();
	self.u.end_frame();
	self.r.end_frame();
	return clicked;
}

fn void long_press_is_a_right_click() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.u.touch = true;
	InputEvent down = { .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::PRESS, .x = 20, .y = 10, .time = 10.0 };
	InputEvent up = { .kind = MOUSE_BUTTON, .key = gfx::MOUSE_BUTTON_LEFT, .action = (int)gfx::RELEASE, .x = 20, .y = 10, .time = 10.8 };
	// A quick tap clicks.
	h.event_frame({ down }, 10.0, 20, 10);
	assert(h.event_frame({ up }, 10.1, 20, 10), "a tap clicks");
	// Held still: after LONG_PRESS it turns into the right button, and the button isn't clicked.
	down.time = 11.0;
	h.event_frame({ down }, 11.0, 20, 10);
	h.event_frame({}, 11.2, 20, 10);
	assert(!h.u.in.right_pressed, "not yet");
	h.event_frame({}, 11.6, 20, 10);
	assert(h.u.in.right_pressed && h.u.in.right_down && !h.u.in.down, "a right press now");
	h.event_frame({}, 11.7, 20, 10);
	assert(!h.u.in.right_pressed && h.u.in.right_down, "held: a right drag");
	assert(!h.event_frame({ up }, 11.8, 20, 10), "lifting doesn't click the button");
	assert(h.u.in.right_released && !h.u.in.right_down);
	// A press that moves isn't a long press.
	down.time = 13.0;
	h.event_frame({ down }, 13.0, 20, 10);
	h.event_frame({}, 13.2, 60, 10);
	h.event_frame({}, 13.8, 60, 10);
	assert(!h.u.in.right_pressed && h.u.in.down);
	// Desktop: no long presses.
	h.event_frame({ up }, 13.9, 60, 10);
	h.u.touch = false;
	down.time = 15.0;
	h.event_frame({ down }, 15.0, 20, 10);
	h.event_frame({}, 16.0, 20, 10);
	assert(!h.u.in.right_pressed && h.u.in.down);
}
