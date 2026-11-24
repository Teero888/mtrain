// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import glfw, opengl, std::io, std::collections::list, std::math;

faultdef GLFW_INIT_FAILED, WINDOW_CREATE_FAILED, GL_LOAD_FAILED;

// The vendored binding declares the drop callback's paths as a C3 slice, which does not match GLFW's
// C signature (const char**); declare it correctly here.
alias DropFn = fn void(GlfwWindow* window, CInt count, ZString* paths);
extern fn DropFn glfw_set_drop_callback(GlfwWindow* window, DropFn callback) @cname("glfwSetDropCallback");

enum InputKind : char
{
	KEY,
	CHAR,
	MOUSE_BUTTON,
	MOUSE_MOVE,
	SCROLL,
}

<* One raw input event from GLFW. Positions are in framebuffer pixels. *>
struct InputEvent
{
	InputKind kind;
	int key;       // GLFW key code or mouse button
	int scancode;
	int action;    // glfw::PRESS / RELEASE / REPEAT
	int mods;
	uint codepoint;
	double x, y;   // mouse position, or scroll offsets
	double time;   // glfw::getTime() seconds
	bool consumed; // already handled (e.g. typed into the incremental search); the UI ignores it
}

struct Window
{
	GlfwWindow* handle;
	int win_w, win_h;    // window size in screen coordinates
	int fb_w, fb_h;      // framebuffer size in pixels
	float content_scale; // monitor content scale (HiDPI)
	bool borderless;     // borderless fullscreen active (D50)
	int saved_x, saved_y, saved_w, saved_h;
	double mouse_x, mouse_y;
	List{InputEvent} events;
	List{String} dropped; // file paths dropped onto the window since the last take_dropped()
}

Window* g_window @private;

// X11 primary selection (D92). Exported by libglfw's X11 backend (GLFW >= 3.3) but not by the C3 binding.
extern fn void glfw_set_x11_selection(ZString s) @cname("glfwSetX11SelectionString") @feat(LINUX);
extern fn ZString glfw_get_x11_selection() @cname("glfwGetX11SelectionString") @feat(LINUX);

bool quiet_errors @private; // set while reading an empty clipboard, which GLFW reports as an error

fn void on_error(int code, ZString desc) @private
{
	if (quiet_errors) return;
	io::eprintfn("GLFW error %d: %s", code, desc);
}

<* The clipboard (Ctrl+C/V) or, with primary = true, the X11 primary selection; "" when empty/unavailable. *>
fn String get_clipboard(GlfwWindow* w, bool primary)
{
	quiet_errors = true;
	defer quiet_errors = false;
	ZString s;
	if (primary)
	{
		$if env::LINUX:
			if (glfw::getPlatform() == glfw::GLFW_PLATFORM_X11) s = glfw_get_x11_selection();
		$endif
	}
	else
	{
		s = glfw::getClipboardString(w);
	}
	return s ? s.str_view() : "";
}

fn void set_clipboard(GlfwWindow* w, bool primary, String text)
{
	@pool()
	{
		ZString z = text.zstr_tcopy();
		if (primary)
		{
			$if env::LINUX:
				if (glfw::getPlatform() == glfw::GLFW_PLATFORM_X11) glfw_set_x11_selection(z);
			$endif
			return;
		}
		glfw::setClipboardString(w, z);
	};
}

fn void push_event(InputEvent ev) @private
{
	if (!g_window) return;
	ev.time = glfw::getTime();
	g_window.events.push(ev);
}

fn void on_key(GlfwWindow* w, int key, int scancode, int action, int mods) @private
{
	push_event({ .kind = KEY, .key = key, .scancode = scancode, .action = action, .mods = mods });
}

fn void on_char(GlfwWindow* w, uint codepoint) @private
{
	push_event({ .kind = CHAR, .codepoint = codepoint });
}

fn void on_mouse_button(GlfwWindow* w, int button, int action, int mods) @private
{
	push_event({ .kind = MOUSE_BUTTON, .key = button, .action = action, .mods = mods,
	             .x = g_window.mouse_x, .y = g_window.mouse_y });
}

fn void on_cursor_pos(GlfwWindow* w, double x, double y) @private
{
	// Screen coordinates -> framebuffer pixels.
	double sx = g_window.win_w > 0 ? (double)g_window.fb_w / g_window.win_w : 1.0;
	double sy = g_window.win_h > 0 ? (double)g_window.fb_h / g_window.win_h : 1.0;
	g_window.mouse_x = x * sx;
	g_window.mouse_y = y * sy;
	push_event({ .kind = MOUSE_MOVE, .x = g_window.mouse_x, .y = g_window.mouse_y });
}

fn void on_scroll(GlfwWindow* w, double dx, double dy) @private
{
	push_event({ .kind = SCROLL, .x = dx, .y = dy });
}

fn void on_drop(GlfwWindow* w, CInt count, ZString* paths) @private
{
	if (!g_window) return;
	for (int i = 0; i < count; i++) g_window.dropped.push(paths[i].str_view().copy(mem));
}

<* Paths dropped onto the window; the caller owns (and frees) the strings. *>
fn String[] Window.take_dropped(&self, Allocator allocator)
{
	String[] out = self.dropped.to_array(allocator);
	self.dropped.clear();
	return out;
}

<* Create the main window with an OpenGL 3.3 core context (D05), vsync off (D30). *>
fn Window*? create(String title, int width, int height, bool visible = true)
{
	glfw::setErrorCallback(&on_error);
	if (!glfw::init()) return GLFW_INIT_FAILED~;
	glfw::windowHint(glfw::CONTEXT_VERSION_MAJOR, 3);
	glfw::windowHint(glfw::CONTEXT_VERSION_MINOR, 3);
	glfw::windowHint(glfw::OPENGL_PROFILE, glfw::OPENGL_CORE_PROFILE);
	glfw::windowHint(glfw::OPENGL_FORWARD_COMPAT, 1);
	glfw::windowHint(glfw::SCALE_TO_MONITOR, 1);
	glfw::windowHint(glfw::VISIBLE, visible ? 1 : 0);
	GlfwWindow* h = glfw::createWindow(width, height, title.zstr_tcopy(), null, null);
	if (!h)
	{
		glfw::terminate();
		return WINDOW_CREATE_FAILED~;
	}
	glfw::makeContextCurrent(h);
	glfw::swapInterval(0);
	if (catch opengl::init((GLLoadFn)&glfw::getProcAddress))
	{
		glfw::destroyWindow(h);
		glfw::terminate();
		return GL_LOAD_FAILED~;
	}
	Window* win = mem::new(Window);
	win.handle = h;
	win.events.init(mem);
	win.dropped.init(mem);
	g_window = win;
	glfw::setKeyCallback(h, &on_key);
	glfw::setCharCallback(h, &on_char);
	glfw::setMouseButtonCallback(h, &on_mouse_button);
	glfw::setCursorPosCallback(h, &on_cursor_pos);
	glfw::setScrollCallback(h, &on_scroll);
	glfw_set_drop_callback(h, &on_drop);
	win.update_sizes();
	return win;
}

fn void Window.destroy(&self)
{
	self.events.free();
	foreach (s : self.dropped) free(s);
	self.dropped.free();
	glfw::destroyWindow(self.handle);
	glfw::terminate();
	if (g_window == self) g_window = null;
	free(self);
}

fn void Window.update_sizes(&self)
{
	glfw::getWindowSize(self.handle, &self.win_w, &self.win_h);
	glfw::getFramebufferSize(self.handle, &self.fb_w, &self.fb_h);
	float sx, sy;
	glfw::getWindowContentScale(self.handle, &sx, &sy);
	self.content_scale = math::max(sx, sy);
	if (self.content_scale <= 0) self.content_scale = 1;
}

<* Clears last frame's events, then polls new ones. *>
fn void Window.poll(&self)
{
	self.events.clear();
	glfw::pollEvents();
	self.update_sizes();
}

fn bool Window.should_close(&self) => glfw::windowShouldClose(self.handle) != 0;
fn void Window.request_close(&self) => glfw::setWindowShouldClose(self.handle, 1);
fn void Window.swap(&self) => glfw::swapBuffers(self.handle);

fn GlfwMonitor* Window.current_monitor(&self)
{
	GlfwMonitor* m = glfw::getWindowMonitor(self.handle);
	if (m) return m;
	// Windowed: pick the monitor containing the window centre.
	int count;
	GlfwMonitor** monitors = glfw::getMonitors(&count);
	int wx, wy;
	glfw::getWindowPos(self.handle, &wx, &wy);
	int cx = wx + self.win_w / 2;
	int cy = wy + self.win_h / 2;
	for (int i = 0; i < count; i++)
	{
		int mx, my;
		glfw::getMonitorPos(monitors[i], &mx, &my);
		GlfwVidMode* mode = glfw::getVideoMode(monitors[i]);
		if (!mode) continue;
		if (cx >= mx && cy >= my && cx < mx + mode.width && cy < my + mode.height) return monitors[i];
	}
	return glfw::getPrimaryMonitor();
}

<* Refresh rate of the monitor the window is on (60 if unknown). *>
fn int Window.refresh_rate(&self)
{
	GlfwMonitor* m = self.current_monitor();
	if (!m) return 60;
	GlfwVidMode* mode = glfw::getVideoMode(m);
	if (!mode || mode.refreshRate <= 0) return 60;
	return mode.refreshRate;
}

<* Borderless fullscreen on the current monitor, or back to the saved window (D50). *>
fn void Window.set_borderless(&self, bool on)
{
	if (on == self.borderless) return;
	if (on)
	{
		GlfwMonitor* m = self.current_monitor();
		if (!m) return;
		GlfwVidMode* mode = glfw::getVideoMode(m);
		if (!mode) return;
		glfw::getWindowPos(self.handle, &self.saved_x, &self.saved_y);
		self.saved_w = self.win_w;
		self.saved_h = self.win_h;
		glfw::setWindowMonitor(self.handle, m, 0, 0, mode.width, mode.height, mode.refreshRate);
	}
	else
	{
		glfw::setWindowMonitor(self.handle, null, self.saved_x, self.saved_y, self.saved_w, self.saved_h, 0);
	}
	self.borderless = on;
	self.update_sizes();
}

fn double time() => glfw::getTime();
