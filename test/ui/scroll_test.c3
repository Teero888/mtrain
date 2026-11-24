// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui_test;
import mtrain::ui, mtrain::gfx, glfw, std::math;

const gfx::Rect AREA = { 0, 0, 400, 200 };

<* One frame of a scroll area holding `rows` rows of 40 units; returns the first row's rect. *>
fn gfx::Rect Harness.scroll_frame(&self, int rows = 20, float mx = 100, float my = 100, bool press = false, bool release = false,
                                  float wheel = 0, int mods = 0)
{
	Ui* u = self.begin(mx, my, press: press, release: release, mods: mods);
	u.in.scroll = wheel;
	u.begin_scroll("list", AREA);
	gfx::Rect first;
	for (int i = 0; i < rows; i++)
	{
		gfx::Rect r = u.next_rect(0, 40);
		if (i == 0) first = r;
	}
	u.end_scroll(AREA);
	self.end();
	return first;
}

fn ScrollState* Harness.list_state(&self) => self.u.scroll_state(self.u.id("list"));

fn void wheel_glides_and_clamps() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	gfx::Rect first = h.scroll_frame();
	assert(first.w == AREA.w - ui::BAR_ZONE - ui::SCROLL_PAD, "rows leave room for the bar and the focus ring");
	assert(first.x == AREA.x + ui::SCROLL_PAD && first.y == AREA.y + ui::SCROLL_PAD, "inset so focus rings are not clipped");
	ScrollState* st = h.list_state();
	float max_off = st.max_offset();
	assert(max_off > 700 && max_off < 800, "content 8 + 20 x 48 - 200 = %f", max_off);
	h.scroll_frame(wheel: -1);
	assert(st.target == ui::WHEEL_STEP);
	assert(st.offset > 0 && st.offset < st.target, "D94: glides (offset %f)", st.offset);
	for (int i = 0; i < 30; i++) h.scroll_frame();
	assert(st.offset == st.target, "arrives");
	first = h.scroll_frame();
	assert(first.y == ui::SCROLL_PAD - ui::WHEEL_STEP, "content moved up by the offset");
	h.scroll_frame(wheel: -100);
	assert(st.target == max_off, "clamped at the end");
	h.scroll_frame(wheel: 100);
	assert(st.target == 0, "clamped at the start");
	// Wheel outside the area does nothing.
	h.scroll_frame(mx: 600, my: 100, wheel: -1);
	assert(st.target == 0);
}

fn void thumb_drag_follows_the_mouse() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.scroll_frame();
	ScrollState* st = h.list_state();
	float thumb_h = st.thumb_h();
	float travel = AREA.h - thumb_h;
	// Grab the thumb 10 units below its top and drag down by 100.
	h.scroll_frame(mx: 395, my: 10, press: true);
	assert(st.dragging && st.drag_moved && st.target == 0);
	h.scroll_frame(mx: 395, my: 110);
	float want = 100 / travel * st.max_offset();
	assert(math::abs(st.offset - want) < 0.01f, "no gliding while dragging: %f vs %f", st.offset, want);
	h.scroll_frame(mx: 395, my: 500); // far below: clamped
	assert(st.offset == st.max_offset());
	h.scroll_frame(mx: 395, my: 500, release: true);
	assert(!st.dragging);
	// Rows under the drag never saw the press: a row click elsewhere still works independently.
	assert(h.u.active == 0 || !h.u.in.down);
}

fn void track_click_jumps_there() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.scroll_frame();
	ScrollState* st = h.list_state();
	float thumb_h = st.thumb_h();
	// D93: a click below the thumb centres the thumb on the click and glides there.
	h.scroll_frame(mx: 395, my: 150, press: true);
	float want = st.offset_for_thumb(150 - thumb_h / 2);
	assert(math::abs(st.target - want) < 0.01f);
	assert(st.offset > 0 && st.offset < st.target, "glides");
	// Moving the mouse while still holding drags directly from that grip.
	h.scroll_frame(mx: 395, my: 160);
	want = st.offset_for_thumb(160 - thumb_h / 2);
	assert(math::abs(st.offset - want) < 0.01f, "%f vs %f", st.offset, want);
	h.scroll_frame(mx: 395, my: 160, release: true);
	assert(!st.dragging);
}

fn void reveal_set_and_shrinking_content() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.scroll_frame();
	ScrollState* st = h.list_state();
	h.u.scroll_reveal("list", 500, 540);
	assert(st.target == 340, "bottom edge of the row at the bottom of the view");
	h.u.scroll_reveal("list", 100, 140);
	assert(st.target == 100, "top edge of the row at the top of the view");
	h.u.scroll_set("list", 300);
	assert(st.offset == 300 && st.target == 300, "set does not glide");
	h.scroll_frame(rows: 3); // content now fits
	assert(st.offset == 0 && st.target == 0, "clamped when the content shrinks");
	assert(st.max_offset() == 0);
}

fn void shift_drags_the_thumb_slower() @test
{
	Harness h;
	h.init();
	defer h.destroy();
	h.scroll_frame();
	ScrollState* st = h.list_state();
	// D96: Shift on the thumb: 100 units of mouse movement move the thumb 10.
	h.scroll_frame(mx: 395, my: 10, press: true, mods: glfw::MOD_SHIFT);
	h.scroll_frame(mx: 395, my: 110, mods: glfw::MOD_SHIFT);
	assert(math::abs(st.offset - st.offset_for_thumb(10)) < 0.01f, "%f", st.offset);
	// Shift released mid-drag: full speed from there, no jump.
	h.scroll_frame(mx: 395, my: 120);
	assert(math::abs(st.offset - st.offset_for_thumb(20)) < 0.01f, "%f", st.offset);
	h.scroll_frame(mx: 395, my: 120, release: true);
	// Shift+click on the track does not jump; dragging from there is fine-grained.
	h.u.scroll_set("list", 0);
	h.scroll_frame(mx: 395, my: 150, press: true, mods: glfw::MOD_SHIFT);
	assert(st.target == 0 && st.offset == 0, "no jump");
	h.scroll_frame(mx: 395, my: 170, mods: glfw::MOD_SHIFT);
	assert(math::abs(st.offset - st.offset_for_thumb(2)) < 0.01f, "%f", st.offset);
	h.scroll_frame(mx: 395, my: 170, release: true);
}
