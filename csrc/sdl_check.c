// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Build-time check that src/gfx/sdl.c3's own declarations (D329) match the SDL headers mtrain is built against:
// if SDL changes a struct or a constant, the build stops here instead of misreading events at run time.
#include <SDL3/SDL.h>
#include <stddef.h>

// An array of negative size stops the build: unlike _Static_assert, this works in every C compiler's default mode
// (MSVC's cl.exe knows _Static_assert only with /std:c11).
#define SAME_NAME2(line) sdl_check_##line
#define SAME_NAME(line) SAME_NAME2(line)
#define SAME(a, b) typedef char SAME_NAME(__LINE__)[((a) == (b)) ? 1 : -1]
// Where a pointer after `n` bytes of fields starts: 8-byte aligned on 64-bit, 4-byte on 32-bit ARM (D367).
#define PTR_AFTER(n) (((n) + sizeof(void *) - 1) / sizeof(void *) * sizeof(void *))

SAME(sizeof(SDL_Event), 128);
SAME(offsetof(SDL_KeyboardEvent, scancode), 24);
SAME(offsetof(SDL_KeyboardEvent, mod), 32);
SAME(offsetof(SDL_KeyboardEvent, down), 36);
SAME(offsetof(SDL_KeyboardEvent, repeat), 37);
SAME(offsetof(SDL_TextInputEvent, text), PTR_AFTER(20));
SAME(offsetof(SDL_MouseMotionEvent, x), 28);
SAME(offsetof(SDL_MouseButtonEvent, button), 24);
SAME(offsetof(SDL_MouseButtonEvent, down), 25);
SAME(offsetof(SDL_MouseButtonEvent, x), 28);
SAME(offsetof(SDL_MouseWheelEvent, x), 24);
SAME(offsetof(SDL_MouseWheelEvent, direction), 32);
SAME(offsetof(SDL_DropEvent, data), PTR_AFTER(28) + sizeof(void *));
SAME(offsetof(SDL_DisplayMode, refresh_rate), 20);

SAME(SDL_INIT_VIDEO, 0x20);
SAME(SDL_WINDOW_OPENGL, 0x2);
SAME(SDL_WINDOW_HIDDEN, 0x8);
SAME(SDL_WINDOW_RESIZABLE, 0x20);
SAME(SDL_WINDOW_HIGH_PIXEL_DENSITY, 0x2000);
SAME(SDL_GL_DOUBLEBUFFER, 5);
SAME(SDL_GL_CONTEXT_MAJOR_VERSION, 17);
SAME(SDL_GL_CONTEXT_MINOR_VERSION, 18);
SAME(SDL_GL_CONTEXT_FLAGS, 19);
SAME(SDL_GL_CONTEXT_PROFILE_MASK, 20);
SAME(SDL_GL_CONTEXT_PROFILE_CORE, 0x1);
SAME(SDL_GL_CONTEXT_PROFILE_ES, 0x4);
SAME(SDL_GL_CONTEXT_FORWARD_COMPATIBLE_FLAG, 0x2);
SAME(SDL_EVENT_QUIT, 0x100);
SAME(SDL_EVENT_TERMINATING, 0x101);
SAME(SDL_EVENT_WILL_ENTER_BACKGROUND, 0x103);
SAME(SDL_EVENT_DID_ENTER_BACKGROUND, 0x104);
SAME(SDL_EVENT_DID_ENTER_FOREGROUND, 0x106);
SAME(SDL_TOUCH_MOUSEID, 0xFFFFFFFFu);
SAME(SDL_SCANCODE_AC_BACK, 282);
SAME(offsetof(SDL_MouseButtonEvent, which), 20);
SAME(SDL_EVENT_WINDOW_CLOSE_REQUESTED, 0x210);
SAME(SDL_EVENT_KEY_DOWN, 0x300);
SAME(SDL_EVENT_KEY_UP, 0x301);
SAME(SDL_EVENT_TEXT_INPUT, 0x303);
SAME(SDL_EVENT_MOUSE_MOTION, 0x400);
SAME(SDL_EVENT_MOUSE_BUTTON_DOWN, 0x401);
SAME(SDL_EVENT_MOUSE_BUTTON_UP, 0x402);
SAME(SDL_EVENT_MOUSE_WHEEL, 0x403);
SAME(SDL_EVENT_DROP_FILE, 0x1000);
SAME(SDL_KMOD_SHIFT, 0x0003);
SAME(SDL_KMOD_CTRL, 0x00c0);
SAME(SDL_KMOD_ALT, 0x0300);
SAME(SDL_KMOD_GUI, 0x0c00);
SAME(SDL_KMOD_NUM, 0x1000);
SAME(SDL_KMOD_CAPS, 0x2000);
SAME(SDL_MOUSEWHEEL_FLIPPED, 1);
SAME(SDL_SCANCODE_A, 4);
SAME(SDL_SCANCODE_RETURN, 40);
SAME(SDL_SCANCODE_F1, 58);
SAME(SDL_SCANCODE_KP_1, 89);
SAME(SDL_SCANCODE_F13, 104);
SAME(SDL_SCANCODE_LCTRL, 224);
SAME(SDL_SCANCODE_RGUI, 231);
SAME(SDL_BUTTON_LEFT, 1);
SAME(SDL_BUTTON_MIDDLE, 2);
SAME(SDL_BUTTON_RIGHT, 3);
