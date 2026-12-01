// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The window, its OpenGL context and its input, on SDL3 (D324). This is the only file besides sdl.c3 that talks to
 SDL: the rest of mtrain sees InputEvent with mtrain's own key codes (keys.c3, D328).
*>
module mtrain::gfx;
import mtrain::gfx::sdl, mtrain::store::paths, opengl, std::io, std::collections::list, std::math, std::os::env;

faultdef SDL_INIT_FAILED, WINDOW_CREATE_FAILED, GL_LOAD_FAILED;

enum InputKind : char
{
	KEY,
	CHAR,
	MOUSE_BUTTON,
	MOUSE_MOVE,
	SCROLL,
}

<* One input event. Positions are in framebuffer pixels. *>
struct InputEvent
{
	InputKind kind;
	int key;       // gfx::KEY_* or gfx::MOUSE_BUTTON_*
	int scancode;  // the platform's scancode
	int action;    // gfx::PRESS / RELEASE / REPEAT
	int mods;      // gfx::MOD_* bits
	uint codepoint;
	double x, y;   // mouse position, or scroll offsets
	double time;   // gfx::time() seconds
	bool consumed; // already handled (e.g. typed into the incremental search); the UI ignores it
}

struct Window
{
	void* handle;        // the SDL window; opaque outside src/gfx
	void* gl_context;
	int win_w, win_h;    // window size in screen coordinates
	int fb_w, fb_h;      // size of the safe area in pixels (the whole framebuffer on desktop), which mtrain draws in
	int full_w, full_h;  // the whole framebuffer in pixels
	int safe_x, safe_y;  // the safe area's top left in the framebuffer (Android: clear of camera cutouts)
	float content_scale; // display scale (HiDPI)
	bool borderless;     // borderless fullscreen active (D50)
	bool close_requested;
	// Android: the app is in the background (not visible); went_background / came_back are true for one poll.
	bool background;
	bool went_background;
	bool came_back;
	bool text_input;     // the on-screen keyboard is wanted (Android shows it while this is on)
	double mouse_x, mouse_y;
	List{InputEvent} events;
	List{String} dropped; // file paths dropped onto the window since the last take_dropped()
}

<* Seconds since SDL's start (monotonic). *>
fn double time() => (double)sdl::get_ticks_ns() / 1e9;

<* OpenGL ES 3.0 instead of OpenGL 3.3 core: always on Android; on desktop with MTRAIN_GLES=1 (to test the Android
   rendering path). *>
bool gles;

DString clipboard_text @private;
bool clipboard_ready @private;

<* The clipboard (Ctrl+C/V) or, with primary = true, the primary selection (X11, Wayland); "" when empty. Valid
   until the next call. *>
fn String get_clipboard(Window* w, bool primary)
{
	ZString s = primary ? sdl::get_primary_selection_text() : sdl::get_clipboard_text();
	if (!clipboard_ready) clipboard_text.init(mem);
	clipboard_ready = true;
	clipboard_text.clear();
	if (s)
	{
		clipboard_text.append(s.str_view());
		sdl::free(s);
	}
	return clipboard_text.str_view();
}

fn void set_clipboard(Window* w, bool primary, String text)
{
	@pool()
	{
		ZString z = text.zstr_tcopy();
		if (primary)
		{
			sdl::set_primary_selection_text(z);
		}
		else
		{
			sdl::set_clipboard_text(z);
		}
	};
}

<* Create the main window with an OpenGL 3.3 core context (D05; OpenGL ES 3.0 on Android), vsync off (D30). *>
fn Window*? create(String title, int width, int height, bool visible = true)
{
	sdl::set_app_metadata("mtrain", "0.1.0", "mtrain"); // window class / app id
	// Android: keep the main loop running in the background, so mtrain sees it go there and can save and pause; it
	// draws nothing while there (App.main_loop).
	sdl::set_hint("SDL_ANDROID_BLOCK_ON_PAUSE", "0");
	sdl::set_hint("SDL_ANDROID_TRAP_BACK_BUTTON", "1"); // the back button arrives as a key (Esc, D58 back)
	if (!sdl::init(sdl::INIT_VIDEO))
	{
		io::eprintfn("SDL: %s", sdl::get_error());
		return SDL_INIT_FAILED~;
	}
	// SDL keeps the screensaver off by default; mtrain only holds it off while the piano is in use (D330).
	sdl::enable_screen_saver();
	gles = env::ANDROID || (env::tget_var("MTRAIN_GLES") ?? "") == "1";
	if (gles)
	{
		sdl::gl_set_attribute(sdl::GL_CONTEXT_MAJOR_VERSION, 3);
		sdl::gl_set_attribute(sdl::GL_CONTEXT_MINOR_VERSION, 0);
		sdl::gl_set_attribute(sdl::GL_CONTEXT_PROFILE_MASK, sdl::GL_CONTEXT_PROFILE_ES);
	}
	else
	{
		sdl::gl_set_attribute(sdl::GL_CONTEXT_MAJOR_VERSION, 3);
		sdl::gl_set_attribute(sdl::GL_CONTEXT_MINOR_VERSION, 3);
		sdl::gl_set_attribute(sdl::GL_CONTEXT_PROFILE_MASK, sdl::GL_CONTEXT_PROFILE_CORE);
		sdl::gl_set_attribute(sdl::GL_CONTEXT_FLAGS, sdl::GL_CONTEXT_FORWARD_COMPATIBLE_FLAG);
	}
	sdl::gl_set_attribute(sdl::GL_DOUBLEBUFFER, 1);
	ulong flags = sdl::WINDOW_OPENGL | sdl::WINDOW_RESIZABLE | sdl::WINDOW_HIGH_PIXEL_DENSITY | sdl::WINDOW_HIDDEN;
	sdl::SdlWindow* h = sdl::create_window(title.zstr_tcopy(), width, height, flags);
	if (!h)
	{
		io::eprintfn("SDL: %s", sdl::get_error());
		sdl::quit();
		return WINDOW_CREATE_FAILED~;
	}
	// The size is meant at 100 %: scale it to the display (where the system doesn't already, as Wayland does).
	float extra = sdl::get_window_display_scale(h) / sdl::get_window_pixel_density(h);
	if (!env::ANDROID && extra > 0 && math::abs(extra - 1) > 0.01f)
	{
		sdl::set_window_size(h, (CInt)(width * extra), (CInt)(height * extra));
	}
	sdl::SdlGlContext ctx = sdl::gl_create_context(h);
	if (!ctx)
	{
		io::eprintfn("SDL: %s", sdl::get_error());
		sdl::destroy_window(h);
		sdl::quit();
		return WINDOW_CREATE_FAILED~;
	}
	sdl::gl_make_current(h, ctx);
	sdl::gl_set_swap_interval(0);
	if (catch opengl::init((GLLoadFn)&sdl::gl_get_proc_address))
	{
		sdl::gl_destroy_context(ctx);
		sdl::destroy_window(h);
		sdl::quit();
		return GL_LOAD_FAILED~;
	}
	// Desktop: text input stays on (keys type into whatever field has focus). Android: only while a text field has
	// focus (set_text_input), since it brings up the on-screen keyboard.
	if (!env::ANDROID) sdl::start_text_input(h);
	if (visible) sdl::show_window(h);
	Window* win = mem::new(Window);
	win.handle = h;
	win.gl_context = ctx;
	win.events.init(mem);
	win.dropped.init(mem);
	if (env::ANDROID)
	{
		// Full screen without the system bars (immersive); the window can't leave it there (D50 is desktop only).
		sdl::set_window_fullscreen(h, true);
		win.borderless = true;
	}
	win.update_sizes();
	return win;
}

fn void Window.destroy(&self)
{
	self.events.free();
	foreach (s : self.dropped) free(s);
	self.dropped.free();
	sdl::gl_destroy_context(self.gl_context);
	sdl::destroy_window(self.handle);
	sdl::quit();
	free(self);
}

fn void Window.update_sizes(&self)
{
	sdl::get_window_size(self.handle, &self.win_w, &self.win_h);
	sdl::get_window_size_in_pixels(self.handle, &self.full_w, &self.full_h);
	self.fb_w = self.full_w;
	self.fb_h = self.full_h;
	// The whole screen, also on Android: the owner wants no borders where the (hidden) system bars and the camera
	// hole are. safe_x/safe_y stay for a later inset, if one is ever wanted.
	self.safe_x = self.safe_y = 0;
	self.content_scale = sdl::get_window_display_scale(self.handle);
	if (self.content_scale <= 0) self.content_scale = 1;
}

<* Paths dropped onto the window; the caller owns (and frees) the strings. *>
fn String[] Window.take_dropped(&self, Allocator allocator)
{
	String[] out = self.dropped.to_array(allocator);
	self.dropped.clear();
	return out;
}

fn void Window.push(&self, InputEvent ev)
{
	ev.time = time();
	self.events.push(ev);
}

<* Screen coordinates -> pixels in the safe area. *>
fn void Window.set_mouse(&self, float x, float y)
{
	double sx = self.win_w > 0 ? (double)self.full_w / self.win_w : 1.0;
	double sy = self.win_h > 0 ? (double)self.full_h / self.win_h : 1.0;
	self.mouse_x = x * sx - self.safe_x;
	self.mouse_y = y * sy - self.safe_y;
}

<* Clears last frame's events, then polls new ones. *>
fn void Window.poll(&self)
{
	self.events.clear();
	self.went_background = false;
	self.came_back = false;
	self.update_sizes();
	self.take_picked();
	sdl::Event e;
	while (sdl::poll_event(&e))
	{
		switch (e.type)
		{
			case sdl::EVENT_QUIT:
			case sdl::EVENT_WINDOW_CLOSE_REQUESTED:
				self.close_requested = true;
			case sdl::EVENT_TERMINATING:
				self.went_background = true; // save now: Android ends the app
				self.close_requested = true;
			case sdl::EVENT_WILL_ENTER_BACKGROUND:
			case sdl::EVENT_DID_ENTER_BACKGROUND:
				if (!self.background) self.went_background = true;
				self.background = true;
			case sdl::EVENT_DID_ENTER_FOREGROUND:
				if (self.background) self.came_back = true;
				self.background = false;
			case sdl::EVENT_KEY_DOWN:
			case sdl::EVENT_KEY_UP:
				sdl::KeyboardEvent* k = (sdl::KeyboardEvent*)&e;
				int key = key_from_scancode(k.scancode);
				if (key == KEY_UNKNOWN) break;
				int action = !k.down ? RELEASE : (k.repeat ? REPEAT : PRESS);
				self.push({ .kind = KEY, .key = key, .scancode = (int)k.scancode, .action = action,
				            .mods = mods_from_sdl(k.mod) });
			case sdl::EVENT_TEXT_INPUT:
				sdl::TextInputEvent* t = (sdl::TextInputEvent*)&e;
				if (!t.text) break;
				String s = t.text.str_view();
				usz i = 0;
				while (i < s.len)
				{
					uint cp = utf8_next(s, &i);
					if (cp) self.push({ .kind = CHAR, .codepoint = cp });
				}
			case sdl::EVENT_MOUSE_MOTION:
				sdl::MouseMotionEvent* m = (sdl::MouseMotionEvent*)&e;
				self.set_mouse(m.x, m.y);
				self.push({ .kind = MOUSE_MOVE, .x = self.mouse_x, .y = self.mouse_y });
			case sdl::EVENT_MOUSE_BUTTON_DOWN:
			case sdl::EVENT_MOUSE_BUTTON_UP:
				sdl::MouseButtonEvent* b = (sdl::MouseButtonEvent*)&e;
				self.set_mouse(b.x, b.y);
				self.push({ .kind = MOUSE_BUTTON, .key = mouse_button_from_sdl(b.button), .action = b.down ? PRESS : RELEASE,
				            .mods = mods_from_sdl(sdl::get_mod_state()), .x = self.mouse_x, .y = self.mouse_y });
			case sdl::EVENT_MOUSE_WHEEL:
				sdl::MouseWheelEvent* w = (sdl::MouseWheelEvent*)&e;
				double flip = w.direction == sdl::MOUSEWHEEL_FLIPPED ? -1 : 1;
				self.push({ .kind = SCROLL, .x = (double)w.x * flip, .y = (double)w.y * flip });
			case sdl::EVENT_DROP_FILE:
				sdl::DropEvent* d = (sdl::DropEvent*)&e;
				if (d.data) self.dropped.push(paths::to_slashes(d.data.str_view().copy(mem)));
			default:
				break;
		}
	}
}

<* The next code point of UTF-8 text at *i (advancing it); 0 for a malformed byte, which is skipped. *>
fn uint utf8_next(String s, usz* i) @private
{
	char c = s[*i];
	usz n = c < 0x80 ? 1 : (c >> 5) == 0x6 ? 2 : (c >> 4) == 0xe ? 3 : (c >> 3) == 0x1e ? 4 : 0;
	if (n == 0 || *i + n > s.len)
	{
		(*i)++;
		return 0;
	}
	uint cp = n == 1 ? c : c & (0x7f >> (int)n);
	for (usz k = 1; k < n; k++) cp = (cp << 6) | (s[*i + k] & 0x3f);
	*i += n;
	return cp;
}

fn bool Window.should_close(&self) => self.close_requested;
fn void Window.request_close(&self) => self.close_requested = true;
fn void Window.swap(&self) => sdl::gl_swap_window(self.handle);
fn void Window.set_vsync(&self, bool on) => sdl::gl_set_swap_interval(on ? 1 : 0);

<* Android: shows the on-screen keyboard while a text field wants typing. Desktop keeps text input on throughout. *>
fn void Window.set_text_input(&self, bool on)
{
	if (!env::ANDROID || on == self.text_input) return;
	self.text_input = on;
	if (on)
	{
		sdl::start_text_input(self.handle);
	}
	else
	{
		sdl::stop_text_input(self.handle);
	}
}

<* Refresh rate of the display the window is on, as reported (59.94 stays 59.94; 60 if unknown). *>
fn double Window.refresh_hz(&self)
{
	sdl::DisplayMode* mode = sdl::get_current_display_mode(sdl::get_display_for_window(self.handle));
	if (!mode || mode.refresh_rate <= 0) return 60;
	return mode.refresh_rate;
}

<* The same in whole Hz. *>
fn int Window.refresh_rate(&self) => (int)math::round(self.refresh_hz());

<* Borderless fullscreen on the current display, or back to the window as it was (D50). *>
fn void Window.set_borderless(&self, bool on)
{
	if (on == self.borderless || env::ANDROID) return;
	sdl::set_window_fullscreen(self.handle, on);
	self.borderless = on;
	self.update_sizes();
}
