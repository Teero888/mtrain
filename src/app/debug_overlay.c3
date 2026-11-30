// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Developer overlay (D29): Dear ImGui through cimgui, only in debug builds (D37, feature IMGUI).
 Release builds get the no-op version at the bottom of this file.
*>
module mtrain::app::debug @feat(IMGUI);
import mtrain::gfx, std::io;

struct ImVec2
{
	float x, y;
}

extern fn bool mt_imgui_init(void* window, void* gl_context);
extern fn void mt_imgui_process_event(void* event);
extern fn void mt_imgui_begin_frame();
extern fn void mt_imgui_end_frame();
extern fn bool mt_imgui_wants_mouse();
extern fn bool mt_imgui_wants_keyboard();
extern fn void mt_imgui_shutdown();
extern fn bool igBegin(ZString name, bool* p_open, int flags);
extern fn void igEnd();
extern fn void igTextUnformatted(ZString text, ZString text_end);
extern fn void igSeparator();
extern fn bool igCheckbox(ZString label, bool* v);
extern fn bool igSliderFloat(ZString label, float* v, float min, float max, ZString fmt, int flags);
extern fn bool igSliderInt(ZString label, int* v, int min, int max, ZString fmt, int flags);
extern fn void igPlotLines_FloatPtr(ZString label, float* values, int count, int offset, ZString overlay,
                                    float scale_min, float scale_max, ImVec2 size, int stride);
extern fn void igSetNextWindowPos(ImVec2 pos, int cond, ImVec2 pivot);
extern fn void igSetNextWindowBgAlpha(float alpha);
extern fn void igShowDemoWindow(bool* open);

const bool AVAILABLE = true;
const int COND_FIRST_USE_EVER = 1 << 2;
const int FLAG_ALWAYS_AUTO_RESIZE = 1 << 6;

bool initialised;

fn bool init(gfx::Window* window)
{
	initialised = mt_imgui_init(window.handle, window.gl_context);
	if (initialised) gfx::set_raw_event_hook(&mt_imgui_process_event);
	if (!initialised) io::eprintn("Dear ImGui overlay failed to initialise");
	return initialised;
}

fn void shutdown()
{
	if (initialised)
	{
		gfx::set_raw_event_hook(null);
		mt_imgui_shutdown();
	}
	initialised = false;
}

fn void begin_frame() { if (initialised) mt_imgui_begin_frame(); }
fn void end_frame() { if (initialised) mt_imgui_end_frame(); }
fn bool wants_mouse() => initialised && mt_imgui_wants_mouse();
fn bool wants_keyboard() => initialised && mt_imgui_wants_keyboard();

// The wrappers use the temp allocator; the main loop wraps every frame in @pool().

<* Draws a line of text (any length) without printf-style formatting. *>
fn void text(String s) => igTextUnformatted(s.zstr_tcopy(), null);

fn bool begin(String title)
{
	igSetNextWindowPos({ 12, 12 }, COND_FIRST_USE_EVER, { 0, 0 });
	igSetNextWindowBgAlpha(0.85f);
	return igBegin(title.zstr_tcopy(), null, FLAG_ALWAYS_AUTO_RESIZE);
}

fn void end() => igEnd();
fn void separator() => igSeparator();
fn bool checkbox(String label, bool* v) => igCheckbox(label.zstr_tcopy(), v);
fn bool slider_float(String label, float* v, float min, float max, String fmt = "%.2f")
	=> igSliderFloat(label.zstr_tcopy(), v, min, max, fmt.zstr_tcopy(), 0);
fn bool slider_int(String label, int* v, int min, int max)
	=> igSliderInt(label.zstr_tcopy(), v, min, max, "%d", 0);
fn void plot(String label, float[] values, int offset, float min, float max, float w, float h)
	=> igPlotLines_FloatPtr(label.zstr_tcopy(), values.ptr, (int)values.len, offset, null, min, max, { w, h }, float::size);
fn void demo_window(bool* open) => igShowDemoWindow(open);

module mtrain::app::debug @feat(!IMGUI);
import mtrain::gfx;

const bool AVAILABLE = false;

fn bool init(gfx::Window* window) => false;
fn void shutdown() {}
fn void begin_frame() {}
fn void end_frame() {}
fn bool wants_mouse() => false;
fn bool wants_keyboard() => false;
fn bool begin(String title) => false;
fn void end() {}
fn void text(String s) {}
fn void separator() {}
fn bool checkbox(String label, bool* v) => false;
fn bool slider_float(String label, float* v, float min, float max, String fmt = "%.2f") => false;
fn bool slider_int(String label, int* v, int min, int max) => false;
fn void plot(String label, float[] values, int offset, float min, float max, float w, float h) {}
fn void demo_window(bool* open) {}
