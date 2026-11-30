// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Names for GLFW key codes, used in bindings.ini ("key:Shift+Left") and the binding editor. *>
module mtrain::bind;
import mtrain::gfx;

struct KeyName
{
	int key;
	String name;
}

const KeyName[] KEY_NAMES = {
	{ gfx::KEY_SPACE, "Space" }, { gfx::KEY_ESCAPE, "Escape" }, { gfx::KEY_ENTER, "Enter" },
	{ gfx::KEY_TAB, "Tab" }, { gfx::KEY_BACKSPACE, "Backspace" }, { gfx::KEY_INSERT, "Insert" },
	{ gfx::KEY_DELETE, "Delete" }, { gfx::KEY_RIGHT, "Right" }, { gfx::KEY_LEFT, "Left" },
	{ gfx::KEY_DOWN, "Down" }, { gfx::KEY_UP, "Up" }, { gfx::KEY_PAGE_UP, "PageUp" },
	{ gfx::KEY_PAGE_DOWN, "PageDown" }, { gfx::KEY_HOME, "Home" }, { gfx::KEY_END, "End" },
	{ gfx::KEY_APOSTROPHE, "Apostrophe" }, { gfx::KEY_COMMA, "Comma" }, { gfx::KEY_MINUS, "Minus" },
	{ gfx::KEY_PERIOD, "Period" }, { gfx::KEY_SLASH, "Slash" }, { gfx::KEY_SEMICOLON, "Semicolon" },
	{ gfx::KEY_EQUAL, "Equal" }, { gfx::KEY_LEFT_BRACKET, "LeftBracket" }, { gfx::KEY_BACKSLASH, "Backslash" },
	{ gfx::KEY_RIGHT_BRACKET, "RightBracket" }, { gfx::KEY_GRAVE_ACCENT, "Grave" },
	{ gfx::KEY_KP_0, "Keypad0" }, { gfx::KEY_KP_1, "Keypad1" }, { gfx::KEY_KP_2, "Keypad2" },
	{ gfx::KEY_KP_3, "Keypad3" }, { gfx::KEY_KP_4, "Keypad4" }, { gfx::KEY_KP_5, "Keypad5" },
	{ gfx::KEY_KP_6, "Keypad6" }, { gfx::KEY_KP_7, "Keypad7" }, { gfx::KEY_KP_8, "Keypad8" },
	{ gfx::KEY_KP_9, "Keypad9" }, { gfx::KEY_KP_ENTER, "KeypadEnter" }, { gfx::KEY_KP_ADD, "KeypadPlus" },
	{ gfx::KEY_KP_SUBTRACT, "KeypadMinus" },
};

<* "A".."Z", "0".."9", "F1".."F25" or a name from KEY_NAMES; "" if unknown. *>
fn String key_to_name(int key)
{
	if (key >= gfx::KEY_A && key <= gfx::KEY_Z) return string::tformat("%c", (char)('A' + key - gfx::KEY_A));
	if (key >= gfx::KEY_0 && key <= gfx::KEY_9) return string::tformat("%c", (char)('0' + key - gfx::KEY_0));
	if (key >= gfx::KEY_F1 && key <= gfx::KEY_F25) return string::tformat("F%d", key - gfx::KEY_F1 + 1);
	foreach (k : KEY_NAMES)
	{
		if (k.key == key) return k.name;
	}
	return "";
}

faultdef UNKNOWN_KEY;

fn int? name_to_key(String name)
{
	if (name.len == 1)
	{
		char c = name[0];
		if (c >= 'a' && c <= 'z') c -= 32;
		if (c >= 'A' && c <= 'Z') return gfx::KEY_A + (c - 'A');
		if (c >= '0' && c <= '9') return gfx::KEY_0 + (c - '0');
	}
	if (name.len >= 2 && (name[0] == 'F' || name[0] == 'f'))
	{
		if (try n = name[1..].to_int())
		{
			if (n >= 1 && n <= 25) return gfx::KEY_F1 + n - 1;
		}
	}
	foreach (k : KEY_NAMES)
	{
		if (k.name == name) return k.key;
	}
	return UNKNOWN_KEY~;
}

// Modifier mask bits are GLFW's (MOD_SHIFT, MOD_CONTROL, MOD_ALT, MOD_SUPER); caps/num lock are ignored.
const int MOD_MASK = gfx::MOD_SHIFT | gfx::MOD_CONTROL | gfx::MOD_ALT | gfx::MOD_SUPER;

fn bool is_modifier_key(int key)
{
	return key == gfx::KEY_LEFT_SHIFT || key == gfx::KEY_RIGHT_SHIFT || key == gfx::KEY_LEFT_CONTROL
	    || key == gfx::KEY_RIGHT_CONTROL || key == gfx::KEY_LEFT_ALT || key == gfx::KEY_RIGHT_ALT
	    || key == gfx::KEY_LEFT_SUPER || key == gfx::KEY_RIGHT_SUPER;
}
