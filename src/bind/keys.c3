// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Names for GLFW key codes, used in bindings.ini ("key:Shift+Left") and the binding editor. *>
module mtrain::bind;
import glfw;

struct KeyName
{
	int key;
	String name;
}

const KeyName[] KEY_NAMES = {
	{ glfw::KEY_SPACE, "Space" }, { glfw::KEY_ESCAPE, "Escape" }, { glfw::KEY_ENTER, "Enter" },
	{ glfw::KEY_TAB, "Tab" }, { glfw::KEY_BACKSPACE, "Backspace" }, { glfw::KEY_INSERT, "Insert" },
	{ glfw::KEY_DELETE, "Delete" }, { glfw::KEY_RIGHT, "Right" }, { glfw::KEY_LEFT, "Left" },
	{ glfw::KEY_DOWN, "Down" }, { glfw::KEY_UP, "Up" }, { glfw::KEY_PAGE_UP, "PageUp" },
	{ glfw::KEY_PAGE_DOWN, "PageDown" }, { glfw::KEY_HOME, "Home" }, { glfw::KEY_END, "End" },
	{ glfw::KEY_APOSTROPHE, "Apostrophe" }, { glfw::KEY_COMMA, "Comma" }, { glfw::KEY_MINUS, "Minus" },
	{ glfw::KEY_PERIOD, "Period" }, { glfw::KEY_SLASH, "Slash" }, { glfw::KEY_SEMICOLON, "Semicolon" },
	{ glfw::KEY_EQUAL, "Equal" }, { glfw::KEY_LEFT_BRACKET, "LeftBracket" }, { glfw::KEY_BACKSLASH, "Backslash" },
	{ glfw::KEY_RIGHT_BRACKET, "RightBracket" }, { glfw::KEY_GRAVE_ACCENT, "Grave" },
	{ glfw::KEY_KP_0, "Keypad0" }, { glfw::KEY_KP_1, "Keypad1" }, { glfw::KEY_KP_2, "Keypad2" },
	{ glfw::KEY_KP_3, "Keypad3" }, { glfw::KEY_KP_4, "Keypad4" }, { glfw::KEY_KP_5, "Keypad5" },
	{ glfw::KEY_KP_6, "Keypad6" }, { glfw::KEY_KP_7, "Keypad7" }, { glfw::KEY_KP_8, "Keypad8" },
	{ glfw::KEY_KP_9, "Keypad9" }, { glfw::KEY_KP_ENTER, "KeypadEnter" }, { glfw::KEY_KP_ADD, "KeypadPlus" },
	{ glfw::KEY_KP_SUBTRACT, "KeypadMinus" },
};

<* "A".."Z", "0".."9", "F1".."F25" or a name from KEY_NAMES; "" if unknown. *>
fn String key_to_name(int key)
{
	if (key >= glfw::KEY_A && key <= glfw::KEY_Z) return string::tformat("%c", (char)('A' + key - glfw::KEY_A));
	if (key >= glfw::KEY_0 && key <= glfw::KEY_9) return string::tformat("%c", (char)('0' + key - glfw::KEY_0));
	if (key >= glfw::KEY_F1 && key <= glfw::KEY_F25) return string::tformat("F%d", key - glfw::KEY_F1 + 1);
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
		if (c >= 'A' && c <= 'Z') return glfw::KEY_A + (c - 'A');
		if (c >= '0' && c <= '9') return glfw::KEY_0 + (c - '0');
	}
	if (name.len >= 2 && (name[0] == 'F' || name[0] == 'f'))
	{
		if (try n = name[1..].to_int())
		{
			if (n >= 1 && n <= 25) return glfw::KEY_F1 + n - 1;
		}
	}
	foreach (k : KEY_NAMES)
	{
		if (k.name == name) return k.key;
	}
	return UNKNOWN_KEY~;
}

// Modifier mask bits are GLFW's (MOD_SHIFT, MOD_CONTROL, MOD_ALT, MOD_SUPER); caps/num lock are ignored.
const int MOD_MASK = glfw::MOD_SHIFT | glfw::MOD_CONTROL | glfw::MOD_ALT | glfw::MOD_SUPER;

fn bool is_modifier_key(int key)
{
	return key == glfw::KEY_LEFT_SHIFT || key == glfw::KEY_RIGHT_SHIFT || key == glfw::KEY_LEFT_CONTROL
	    || key == glfw::KEY_RIGHT_CONTROL || key == glfw::KEY_LEFT_ALT || key == glfw::KEY_RIGHT_ALT
	    || key == glfw::KEY_LEFT_SUPER || key == glfw::KEY_RIGHT_SUPER;
}
