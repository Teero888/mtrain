// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The SDL3 functions and event structs mtrain uses (D324, D329: own declarations against the system SDL 3.4).
 Only src/gfx imports this module; the rest of mtrain sees gfx's own window and input types (D328).
 csrc/sdl_check.c checks the struct layouts against SDL's headers at build time.
*>
module mtrain::gfx::sdl;

alias SdlWindow = void;
alias SdlGlContext = void*;
alias DisplayId = uint;

const uint INIT_VIDEO = 0x20;

const ulong WINDOW_OPENGL = 0x2;
const ulong WINDOW_HIDDEN = 0x8;
const ulong WINDOW_RESIZABLE = 0x20;
const ulong WINDOW_HIGH_PIXEL_DENSITY = 0x2000;

// SDL_GLAttr
const CInt GL_DOUBLEBUFFER = 5;
const CInt GL_CONTEXT_MAJOR_VERSION = 17;
const CInt GL_CONTEXT_MINOR_VERSION = 18;
const CInt GL_CONTEXT_FLAGS = 19;
const CInt GL_CONTEXT_PROFILE_MASK = 20;
const CInt GL_CONTEXT_PROFILE_CORE = 0x1;
const CInt GL_CONTEXT_PROFILE_ES = 0x4;
const CInt GL_CONTEXT_FORWARD_COMPATIBLE_FLAG = 0x2;

// SDL_EventType
const uint EVENT_QUIT = 0x100;
const uint EVENT_TERMINATING = 0x101;
const uint EVENT_WILL_ENTER_BACKGROUND = 0x103;
const uint EVENT_DID_ENTER_BACKGROUND = 0x104;
const uint EVENT_DID_ENTER_FOREGROUND = 0x106;
const uint EVENT_WINDOW_CLOSE_REQUESTED = 0x210;
const uint EVENT_KEY_DOWN = 0x300;
const uint EVENT_KEY_UP = 0x301;
const uint EVENT_TEXT_INPUT = 0x303;
const uint EVENT_MOUSE_MOTION = 0x400;
const uint EVENT_MOUSE_BUTTON_DOWN = 0x401;
const uint EVENT_MOUSE_BUTTON_UP = 0x402;
const uint EVENT_MOUSE_WHEEL = 0x403;
const uint EVENT_DROP_FILE = 0x1000;

// SDL_Keymod
const ushort KMOD_SHIFT = 0x0003;
const ushort KMOD_CTRL = 0x00c0;
const ushort KMOD_ALT = 0x0300;
const ushort KMOD_GUI = 0x0c00;
const ushort KMOD_NUM = 0x1000;
const ushort KMOD_CAPS = 0x2000;

const uint MOUSEWHEEL_FLIPPED = 1;
const uint TOUCH_MOUSEID = 0xFFFFFFFF; // mouse events made from touches

<* SDL_Event: a 128-byte union; the fields below are read through the typed views. *>
struct Event
{
	uint type;
	uint reserved;
	ulong timestamp;
	char[112] padding;
}

struct KeyboardEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	uint which;
	uint scancode;
	uint key;
	ushort mod;
	ushort raw;
	bool down;
	bool repeat;
}

struct TextInputEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	ZString text;
}

struct MouseMotionEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	uint which;
	uint state;
	float x, y;
	float xrel, yrel;
}

struct MouseButtonEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	uint which;
	char button;
	bool down;
	char clicks;
	char padding;
	float x, y;
}

struct MouseWheelEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	uint which;
	float x, y;
	uint direction;
	float mouse_x, mouse_y;
	int integer_x, integer_y;
}

struct DropEvent
{
	uint type;
	uint reserved;
	ulong timestamp;
	uint window_id;
	float x, y;
	ZString source;
	ZString data;
}

struct SdlRect
{
	CInt x, y, w, h;
}

struct DisplayMode
{
	DisplayId display_id;
	uint format;
	CInt w, h;
	float pixel_density;
	float refresh_rate;
	CInt refresh_rate_numerator;
	CInt refresh_rate_denominator;
	void* internal;
}

extern fn bool init(uint flags) @cname("SDL_Init");
extern fn void quit() @cname("SDL_Quit");
extern fn ZString get_error() @cname("SDL_GetError");
extern fn bool set_app_metadata(ZString name, ZString version, ZString identifier) @cname("SDL_SetAppMetadata");
extern fn void free(void* mem) @cname("SDL_free");
extern fn ulong get_ticks_ns() @cname("SDL_GetTicksNS");

extern fn bool gl_set_attribute(CInt attr, CInt value) @cname("SDL_GL_SetAttribute");
extern fn SdlGlContext gl_create_context(SdlWindow* window) @cname("SDL_GL_CreateContext");
extern fn bool gl_destroy_context(SdlGlContext context) @cname("SDL_GL_DestroyContext");
extern fn bool gl_make_current(SdlWindow* window, SdlGlContext context) @cname("SDL_GL_MakeCurrent");
extern fn bool gl_set_swap_interval(CInt interval) @cname("SDL_GL_SetSwapInterval");
extern fn bool gl_swap_window(SdlWindow* window) @cname("SDL_GL_SwapWindow");
extern fn void* gl_get_proc_address(ZString name) @cname("SDL_GL_GetProcAddress");

extern fn SdlWindow* create_window(ZString title, CInt w, CInt h, ulong flags) @cname("SDL_CreateWindow");
extern fn void destroy_window(SdlWindow* window) @cname("SDL_DestroyWindow");
extern fn bool get_window_size(SdlWindow* window, CInt* w, CInt* h) @cname("SDL_GetWindowSize");
extern fn bool get_window_size_in_pixels(SdlWindow* window, CInt* w, CInt* h) @cname("SDL_GetWindowSizeInPixels");
extern fn bool set_window_size(SdlWindow* window, CInt w, CInt h) @cname("SDL_SetWindowSize");
extern fn float get_window_display_scale(SdlWindow* window) @cname("SDL_GetWindowDisplayScale");
extern fn float get_window_pixel_density(SdlWindow* window) @cname("SDL_GetWindowPixelDensity");
extern fn bool set_window_fullscreen(SdlWindow* window, bool fullscreen) @cname("SDL_SetWindowFullscreen");
extern fn DisplayId get_display_for_window(SdlWindow* window) @cname("SDL_GetDisplayForWindow");
extern fn DisplayMode* get_current_display_mode(DisplayId display) @cname("SDL_GetCurrentDisplayMode");
extern fn bool show_window(SdlWindow* window) @cname("SDL_ShowWindow");
extern fn bool start_text_input(SdlWindow* window) @cname("SDL_StartTextInput");
extern fn bool get_window_safe_area(SdlWindow* window, SdlRect* rect) @cname("SDL_GetWindowSafeArea");

extern fn bool poll_event(Event* event) @cname("SDL_PollEvent");
extern fn ushort get_mod_state() @cname("SDL_GetModState");

extern fn ZString get_clipboard_text() @cname("SDL_GetClipboardText");
extern fn bool set_clipboard_text(ZString text) @cname("SDL_SetClipboardText");
extern fn ZString get_primary_selection_text() @cname("SDL_GetPrimarySelectionText");
extern fn bool set_primary_selection_text(ZString text) @cname("SDL_SetPrimarySelectionText");

extern fn void* load_file(ZString file, usz* size) @cname("SDL_LoadFile");
extern fn bool set_hint(ZString name, ZString value) @cname("SDL_SetHint");
extern fn bool stop_text_input(SdlWindow* window) @cname("SDL_StopTextInput");
extern fn bool text_input_active(SdlWindow* window) @cname("SDL_TextInputActive");
extern fn ZString get_android_internal_storage_path() @cname("SDL_GetAndroidInternalStoragePath");

extern fn bool disable_screen_saver() @cname("SDL_DisableScreenSaver");
extern fn bool enable_screen_saver() @cname("SDL_EnableScreenSaver");
