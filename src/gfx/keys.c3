// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 mtrain's own key codes, mouse buttons, modifier bits and key actions (D328). Keys are physical positions named
 after the US layout (D327): KEY_Z is the key left of X on any layout. The numbers are the ones GLFW used, so
 ranges the UI relies on (KEY_LEFT_SHIFT..KEY_RIGHT_SUPER, KEY_SPACE..KEY_GRAVE_ACCENT, KEY_KP_0..KEY_KP_EQUAL)
 keep working. window.c3 maps SDL's scancodes onto them.
*>
module mtrain::gfx;
import mtrain::gfx::sdl;

// Key actions (InputEvent.action).
const int RELEASE = 0;
const int PRESS = 1;
const int REPEAT = 2;

// Modifier bits (InputEvent.mods).
const int MOD_SHIFT = 0x0001;
const int MOD_CONTROL = 0x0002;
const int MOD_ALT = 0x0004;
const int MOD_SUPER = 0x0008;
const int MOD_CAPS_LOCK = 0x0010;
const int MOD_NUM_LOCK = 0x0020;

// Mouse buttons (InputEvent.key of a MOUSE_BUTTON event): left, right, middle, then the side buttons from 3 on.
const int MOUSE_BUTTON_LEFT = 0;
const int MOUSE_BUTTON_RIGHT = 1;
const int MOUSE_BUTTON_MIDDLE = 2;
const int MOUSE_BUTTON_4 = 3;
const int MOUSE_BUTTON_5 = 4;
const int MOUSE_BUTTON_6 = 5;
const int MOUSE_BUTTON_7 = 6;
const int MOUSE_BUTTON_8 = 7;

const int KEY_UNKNOWN = -1;
const int KEY_SPACE = 32;
const int KEY_APOSTROPHE = 39;
const int KEY_COMMA = 44;
const int KEY_MINUS = 45;
const int KEY_PERIOD = 46;
const int KEY_SLASH = 47;
const int KEY_0 = 48;
const int KEY_1 = 49;
const int KEY_2 = 50;
const int KEY_3 = 51;
const int KEY_4 = 52;
const int KEY_5 = 53;
const int KEY_6 = 54;
const int KEY_7 = 55;
const int KEY_8 = 56;
const int KEY_9 = 57;
const int KEY_SEMICOLON = 59;
const int KEY_EQUAL = 61;
const int KEY_A = 65;
const int KEY_B = 66;
const int KEY_C = 67;
const int KEY_D = 68;
const int KEY_E = 69;
const int KEY_F = 70;
const int KEY_G = 71;
const int KEY_H = 72;
const int KEY_I = 73;
const int KEY_J = 74;
const int KEY_K = 75;
const int KEY_L = 76;
const int KEY_M = 77;
const int KEY_N = 78;
const int KEY_O = 79;
const int KEY_P = 80;
const int KEY_Q = 81;
const int KEY_R = 82;
const int KEY_S = 83;
const int KEY_T = 84;
const int KEY_U = 85;
const int KEY_V = 86;
const int KEY_W = 87;
const int KEY_X = 88;
const int KEY_Y = 89;
const int KEY_Z = 90;
const int KEY_LEFT_BRACKET = 91;
const int KEY_BACKSLASH = 92;
const int KEY_RIGHT_BRACKET = 93;
const int KEY_GRAVE_ACCENT = 96;
const int KEY_WORLD_1 = 161; // the extra key left of Z on ISO keyboards (< > |)
const int KEY_WORLD_2 = 162;
const int KEY_ESCAPE = 256;
const int KEY_ENTER = 257;
const int KEY_TAB = 258;
const int KEY_BACKSPACE = 259;
const int KEY_INSERT = 260;
const int KEY_DELETE = 261;
const int KEY_RIGHT = 262;
const int KEY_LEFT = 263;
const int KEY_DOWN = 264;
const int KEY_UP = 265;
const int KEY_PAGE_UP = 266;
const int KEY_PAGE_DOWN = 267;
const int KEY_HOME = 268;
const int KEY_END = 269;
const int KEY_CAPS_LOCK = 280;
const int KEY_SCROLL_LOCK = 281;
const int KEY_NUM_LOCK = 282;
const int KEY_PRINT_SCREEN = 283;
const int KEY_PAUSE = 284;
const int KEY_F1 = 290;
const int KEY_F2 = 291;
const int KEY_F3 = 292;
const int KEY_F4 = 293;
const int KEY_F5 = 294;
const int KEY_F6 = 295;
const int KEY_F7 = 296;
const int KEY_F8 = 297;
const int KEY_F9 = 298;
const int KEY_F10 = 299;
const int KEY_F11 = 300;
const int KEY_F12 = 301;
const int KEY_F13 = 302;
const int KEY_F14 = 303;
const int KEY_F15 = 304;
const int KEY_F16 = 305;
const int KEY_F17 = 306;
const int KEY_F18 = 307;
const int KEY_F19 = 308;
const int KEY_F20 = 309;
const int KEY_F21 = 310;
const int KEY_F22 = 311;
const int KEY_F23 = 312;
const int KEY_F24 = 313;
const int KEY_F25 = 314;
const int KEY_KP_0 = 320;
const int KEY_KP_1 = 321;
const int KEY_KP_2 = 322;
const int KEY_KP_3 = 323;
const int KEY_KP_4 = 324;
const int KEY_KP_5 = 325;
const int KEY_KP_6 = 326;
const int KEY_KP_7 = 327;
const int KEY_KP_8 = 328;
const int KEY_KP_9 = 329;
const int KEY_KP_DECIMAL = 330;
const int KEY_KP_DIVIDE = 331;
const int KEY_KP_MULTIPLY = 332;
const int KEY_KP_SUBTRACT = 333;
const int KEY_KP_ADD = 334;
const int KEY_KP_ENTER = 335;
const int KEY_KP_EQUAL = 336;
const int KEY_LEFT_SHIFT = 340;
const int KEY_LEFT_CONTROL = 341;
const int KEY_LEFT_ALT = 342;
const int KEY_LEFT_SUPER = 343;
const int KEY_RIGHT_SHIFT = 344;
const int KEY_RIGHT_CONTROL = 345;
const int KEY_RIGHT_ALT = 346;
const int KEY_RIGHT_SUPER = 347;
const int KEY_MENU = 348;

<* SDL scancode (USB HID usage) -> mtrain key; KEY_UNKNOWN for keys mtrain has no code for. *>
fn int key_from_scancode(uint sc)
{
	switch (sc)
	{
		case 4..29: return KEY_A + (int)sc - 4;
		case 30..38: return KEY_1 + (int)sc - 30;
		case 39: return KEY_0;
		case 40: return KEY_ENTER;
		case 41: return KEY_ESCAPE;
		case 42: return KEY_BACKSPACE;
		case 43: return KEY_TAB;
		case 44: return KEY_SPACE;
		case 45: return KEY_MINUS;
		case 46: return KEY_EQUAL;
		case 47: return KEY_LEFT_BRACKET;
		case 48: return KEY_RIGHT_BRACKET;
		case 49: return KEY_BACKSLASH;
		case 50: return KEY_BACKSLASH; // ISO # ' key, where US boards have backslash
		case 51: return KEY_SEMICOLON;
		case 52: return KEY_APOSTROPHE;
		case 53: return KEY_GRAVE_ACCENT;
		case 54: return KEY_COMMA;
		case 55: return KEY_PERIOD;
		case 56: return KEY_SLASH;
		case 57: return KEY_CAPS_LOCK;
		case 58..69: return KEY_F1 + (int)sc - 58;
		case 70: return KEY_PRINT_SCREEN;
		case 71: return KEY_SCROLL_LOCK;
		case 72: return KEY_PAUSE;
		case 73: return KEY_INSERT;
		case 74: return KEY_HOME;
		case 75: return KEY_PAGE_UP;
		case 76: return KEY_DELETE;
		case 77: return KEY_END;
		case 78: return KEY_PAGE_DOWN;
		case 79: return KEY_RIGHT;
		case 80: return KEY_LEFT;
		case 81: return KEY_DOWN;
		case 82: return KEY_UP;
		case 83: return KEY_NUM_LOCK;
		case 84: return KEY_KP_DIVIDE;
		case 85: return KEY_KP_MULTIPLY;
		case 86: return KEY_KP_SUBTRACT;
		case 87: return KEY_KP_ADD;
		case 88: return KEY_KP_ENTER;
		case 89..97: return KEY_KP_1 + (int)sc - 89;
		case 98: return KEY_KP_0;
		case 99: return KEY_KP_DECIMAL;
		case 100: return KEY_WORLD_1;
		case 101: return KEY_MENU;
		case 103: return KEY_KP_EQUAL;
		case 104..115: return KEY_F13 + (int)sc - 104;
		case 224: return KEY_LEFT_CONTROL;
		case 225: return KEY_LEFT_SHIFT;
		case 226: return KEY_LEFT_ALT;
		case 227: return KEY_LEFT_SUPER;
		case 228: return KEY_RIGHT_CONTROL;
		case 229: return KEY_RIGHT_SHIFT;
		case 230: return KEY_RIGHT_ALT;
		case 231: return KEY_RIGHT_SUPER;
		case 282: return KEY_ESCAPE; // Android's back button (AC Back)
		default: return KEY_UNKNOWN;
	}
}

<* SDL modifier state -> mtrain modifier bits. *>
fn int mods_from_sdl(ushort m)
{
	int mods;
	if (m & sdl::KMOD_SHIFT) mods |= MOD_SHIFT;
	if (m & sdl::KMOD_CTRL) mods |= MOD_CONTROL;
	if (m & sdl::KMOD_ALT) mods |= MOD_ALT;
	if (m & sdl::KMOD_GUI) mods |= MOD_SUPER;
	if (m & sdl::KMOD_CAPS) mods |= MOD_CAPS_LOCK;
	if (m & sdl::KMOD_NUM) mods |= MOD_NUM_LOCK;
	return mods;
}

<* SDL mouse button (1 left, 2 middle, 3 right, 4.. side) -> mtrain mouse button. *>
fn int mouse_button_from_sdl(char b)
{
	switch (b)
	{
		case 1: return MOUSE_BUTTON_LEFT;
		case 2: return MOUSE_BUTTON_MIDDLE;
		case 3: return MOUSE_BUTTON_RIGHT;
		default: return (int)b - 1;
	}
}
