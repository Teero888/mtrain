// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Bindings (D16): every action can have any number of keyboard and MIDI triggers. MIDI triggers remember
 device + channel + message. Bindings work everywhere, at any time; a bound piano key never counts as a played
 note (its events are consumed, and the MIDI layer keeps it away from the live synth).
 Stored in ~/.config/mtrain/bindings.ini:
   [bindings]
   play_pause = key:Space, midi:"Launchkey MK4 49:Launchkey MK4 49 DAW In":ch16:cc:115
   prev_bar = key:Shift+Left
   jump_segment_1 = midi:*:ch10:note:36
*>
module mtrain::bind;
import mtrain::midi, mtrain::store, mtrain::store::paths, mtrain::i18n, glfw;
import std::io, std::math, std::collections::list, std::collections::map, std::hash::fnv64a;

enum TriggerKind : char
{
	KEY,
	MIDI_NOTE,
	MIDI_CC,
	MIDI_PROGRAM,
	MIDI_SYSEX, // D118: one exact SysEx message
	MOUSE,      // D320: a mouse button past the first three (side buttons), with modifiers
}

<* D320: the mouse buttons that can be bound (GLFW numbering from 0): from the fourth on; left, right and middle stay the UI's. *>
const int FIRST_MOUSE_BUTTON = 3;
const int LAST_MOUSE_BUTTON = 7;

struct Trigger
{
	TriggerKind kind;
	int key;       // KEY: GLFW key code; MOUSE: GLFW button (3-7)
	int mods;      // KEY, MOUSE: GLFW modifier bits (MOD_MASK subset)
	String device; // MIDI: full "client:port" name, "" = any device (owned)
	int channel;   // MIDI: 0-15, -1 = any (always -1 for SysEx)
	int number;    // MIDI: note / controller / program
	char[] sysex;  // MIDI_SYSEX: the whole message, F0 ... F7 (owned)
}

fn void Trigger.free(&self)
{
	if (self.device.len) free(self.device);
	if (self.sysex.len) free(self.sysex);
	self.device = {};
	self.sysex = {};
}

fn Trigger Trigger.copy(&self)
{
	Trigger t = *self;
	if (self.device.len) t.device = self.device.copy(mem);
	if (self.sysex.len) t.sysex = copy_bytes(self.sysex);
	return t;
}

fn bool Trigger.same(&self, Trigger* o)
{
	if (self.kind != o.kind) return false;
	if (self.kind == KEY || self.kind == MOUSE) return self.key == o.key && self.mods == o.mods;
	if (self.kind == MIDI_SYSEX) return self.device == o.device && (String)self.sysex == (String)o.sysex;
	return self.device == o.device && self.channel == o.channel && self.number == o.number;
}

fn char[] copy_bytes(char[] b) @private => (char[])((String)b).copy(mem);

<* "F07E7F0601F7" (temp memory). *>
fn String hex_bytes(char[] b, String sep = "")
{
	DString s;
	s.tinit();
	foreach (i, c : b)
	{
		if (i) s.append(sep);
		s.appendf("%02X", c);
	}
	return s.str_view();
}

<* A whole SysEx message in hex (F0 ... F7, at most midi::SYSEX_MAX bytes), allocated with mem. *>
fn char[]? parse_sysex(String hex)
{
	if (hex.len < 4 || hex.len % 2 || hex.len / 2 > midi::SYSEX_MAX) return BAD_TRIGGER~;
	char[] out = mem::new_array(char, hex.len / 2);
	for (sz i = 0; i < out.len; i++)
	{
		int? hi = hex_digit(hex[2 * i]);
		int? lo = hex_digit(hex[2 * i + 1]);
		if (catch hi, lo)
		{
			free(out);
			return BAD_TRIGGER~;
		}
		out[i] = (char)(hi * 16 + lo);
	}
	if (out[0] != 0xF0 || out[^1] != 0xF7)
	{
		free(out);
		return BAD_TRIGGER~;
	}
	return out;
}

fn int? hex_digit(char c) @private
{
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return BAD_TRIGGER~;
}

<* "key:Shift+Left", "mouse:Ctrl+4" (D320: buttons counted from 1), "midi:\"dev\":ch1:note:60", "midi:*:*:cc:64" (temp memory). *>
fn String Trigger.to_string(&self)
{
	if (self.kind == KEY || self.kind == MOUSE)
	{
		DString s;
		s.tinit();
		s.append(self.kind == KEY ? "key:" : "mouse:");
		if (self.mods & glfw::MOD_SHIFT) s.append("Shift+");
		if (self.mods & glfw::MOD_CONTROL) s.append("Ctrl+");
		if (self.mods & glfw::MOD_ALT) s.append("Alt+");
		if (self.mods & glfw::MOD_SUPER) s.append("Super+");
		if (self.kind == MOUSE)
		{
			s.appendf("%d", self.key + 1);
			return s.str_view();
		}
		String name = key_to_name(self.key);
		s.append(name.len ? name : string::tformat("#%d", self.key));
		return s.str_view();
	}
	String dev = self.device.len ? string::tformat("\"%s\"", self.device) : "*";
	if (self.kind == MIDI_SYSEX) return string::tformat("midi:%s:sysex:%s", dev, hex_bytes(self.sysex));
	String ch = self.channel >= 0 ? string::tformat("ch%d", self.channel + 1) : "*";
	String what;
	switch (self.kind)
	{
		case MIDI_NOTE: what = "note";
		case MIDI_CC: what = "cc";
		case MIDI_PROGRAM: what = "program";
		default: what = "?";
	}
	return string::tformat("midi:%s:%s:%s:%d", dev, ch, what, self.number);
}

<* Short form for the binding editor, in the interface's language, e.g. "Shift+Left" or "... MIDI In ch1 note C4". *>
fn String Trigger.describe(&self)
{
	if (self.kind == KEY) return describe_key(self.key, self.mods);
	if (self.kind == MOUSE) return describe_key(-1 - self.key, self.mods);
	String ch = self.channel >= 0 ? string::tformat("ch%d", self.channel + 1) : i18n::tr_or("bind.any_channel", "any ch");
	String dev = self.device.len ? self.device : i18n::tr_or("bind.any_device", "any device");
	if (try colon = dev.rindex_of_char(':')) dev = dev[colon + 1..];
	switch (self.kind)
	{
		case MIDI_NOTE:
			String note = i18n::midi_note(self.number, midi::note_name(self.number));
			return string::tformat(i18n::tr_or("bind.note", "%s %s note %s"), dev, ch, note);
		case MIDI_CC: return string::tformat("%s %s cc%d", dev, ch, self.number);
		case MIDI_PROGRAM: return string::tformat(i18n::tr_or("bind.program", "%s %s program %d"), dev, ch, self.number);
		case MIDI_SYSEX:
			String bytes = hex_bytes(self.sysex[:math::min(self.sysex.len, (sz)8)], " ");
			return string::tformat("%s sysex %s%s", dev, bytes, self.sysex.len > 8 ? " ..." : "");
		default: return "?";
	}
}

<* "Ctrl+Left" with the keys' names in the interface's language (key.<name> in the table). *>
fn String describe_key(int key, int mods) @private
{
	DString s;
	s.tinit();
	const int[4] BITS = { glfw::MOD_SHIFT, glfw::MOD_CONTROL, glfw::MOD_ALT, glfw::MOD_SUPER };
	const String[4] NAMES = { "Shift", "Ctrl", "Alt", "Super" };
	foreach (i, bit : BITS)
	{
		if (mods & bit) s.appendf("%s+", i18n::tr_or(string::tformat("key.%s", NAMES[i]), NAMES[i]));
	}
	if (key < 0)
	{
		// D320: a mouse button (-1 - its GLFW number): "Mouse 4" (back), "Mouse 5" (forward).
		s.append(string::tformat(i18n::tr_or("bind.mouse", "Mouse %d"), -key));
		return s.str_view();
	}
	String name = key_to_name(key);
	s.append(name.len ? i18n::tr_or(string::tformat("key.%s", name), name) : string::tformat("#%d", key));
	return s.str_view();
}

faultdef BAD_TRIGGER;

<* Parses one trigger (see to_string). device is allocated with mem. *>
fn Trigger? parse_trigger(String s)
{
	s = s.trim();
	bool mouse = s.starts_with("mouse:");
	if (s.starts_with("key:") || mouse)
	{
		Trigger t = { .kind = mouse ? MOUSE : KEY };
		String rest = s[mouse ? 6 : 4..];
		while (true)
		{
			sz plus = rest.index_of_char('+') ?? sz::max;
			if (plus == sz::max || plus == rest.len - 1) break; // "Plus" key names have no '+'
			switch (rest[:plus])
			{
				case "Shift": t.mods |= glfw::MOD_SHIFT;
				case "Ctrl": t.mods |= glfw::MOD_CONTROL;
				case "Alt": t.mods |= glfw::MOD_ALT;
				case "Super": t.mods |= glfw::MOD_SUPER;
				default: return BAD_TRIGGER~;
			}
			rest = rest[plus + 1..];
		}
		if (mouse)
		{
			t.key = rest.to_int()! - 1;
			if (t.key < FIRST_MOUSE_BUTTON || t.key > LAST_MOUSE_BUTTON) return BAD_TRIGGER~;
		}
		else if (rest.len > 1 && rest[0] == '#')
		{
			t.key = rest[1..].to_int()!;
		}
		else
		{
			t.key = name_to_key(rest)!;
		}
		return t;
	}
	if (!s.starts_with("midi:")) return BAD_TRIGGER~;
	String rest = s[5..];
	String device = "";
	if (rest.len > 0 && rest[0] == '"')
	{
		sz close = rest[1..].index_of_char('"') ?? sz::max;
		if (close == sz::max) return BAD_TRIGGER~;
		device = rest[1:close];
		rest = rest[close + 2..];
	}
	else if (rest.starts_with("*"))
	{
		rest = rest[1..];
	}
	else
	{
		return BAD_TRIGGER~;
	}
	if (!rest.starts_with(":")) return BAD_TRIGGER~;
	String[] parts = rest[1..].tsplit(":");
	if (parts.len == 2 && parts[0] == "sysex")
	{
		Trigger t = { .kind = MIDI_SYSEX, .channel = -1, .sysex = parse_sysex(parts[1])! };
		if (device.len) t.device = device.copy(mem);
		return t;
	}
	if (parts.len != 3) return BAD_TRIGGER~;
	Trigger t;
	if (parts[0] == "*")
	{
		t.channel = -1;
	}
	else
	{
		if (!parts[0].starts_with("ch")) return BAD_TRIGGER~;
		int ch = parts[0][2..].to_int()!;
		if (ch < 1 || ch > 16) return BAD_TRIGGER~;
		t.channel = ch - 1;
	}
	switch (parts[1])
	{
		case "note": t.kind = MIDI_NOTE;
		case "cc": t.kind = MIDI_CC;
		case "program": t.kind = MIDI_PROGRAM;
		default: return BAD_TRIGGER~;
	}
	t.number = parts[2].to_int()!;
	if (t.number < 0 || t.number > 127) return BAD_TRIGGER~;
	if (device.len) t.device = device.copy(mem);
	return t;
}

<* Splits "a, midi:\"x, y\":..., b" at commas outside quotes (temp memory). *>
fn String[] split_triggers(String s)
{
	List{String} out;
	out.tinit();
	bool quoted = false;
	sz start = 0;
	for (sz i = 0; i <= s.len; i++)
	{
		if (i < s.len && s[i] == '"') quoted = !quoted;
		if (i == s.len || (s[i] == ',' && !quoted))
		{
			String part = s[start:i - start].trim();
			if (part.len) out.push(part);
			start = i + 1;
		}
	}
	return out.to_array(tmem);
}

// ---------------------------------------------------------------------------------------------

struct Bindings
{
	List{Trigger}[Action::len] triggers;
	HashMap{ulong, char} cc_state; // last value per (device, channel, controller), for press detection
	List{Action} fired;            // actions fired since the last clear
	Context context;               // D100: MENU or PLAY; GLOBAL actions always fire
	bool play_below;               // D214: in MENU, PLAY actions fire too, on triggers no MENU action uses
	bool[Action::len] held;        // a trigger of the action is down (key, note or controller), for hold actions (D234)
}

<* An action whose key, note or button is being held down (e.g. hold R to retry, D234). *>
fn bool Bindings.is_held(&self, Action a) => self.held[a.ordinal];


fn void Bindings.init(&self)
{
	foreach (&l : self.triggers) l.init(mem);
	self.cc_state.init(mem);
	self.fired.init(mem);
	self.context = MENU;
	self.set_defaults();
}

fn void Bindings.clear_action(&self, Action a)
{
	foreach (&t : self.triggers[a.ordinal]) t.free();
	self.triggers[a.ordinal].clear();
}

fn void Bindings.free(&self)
{
	foreach (a : Action::values) self.clear_action(a);
	foreach (&l : self.triggers) l.free();
	self.cc_state.free();
	self.fired.free();
}

<* Replaces an action's triggers with a comma-separated list; invalid entries are skipped. *>
fn void Bindings.set_from_string(&self, Action a, String list)
{
	self.clear_action(a);
	@pool()
	{
		foreach (part : split_triggers(list))
		{
			if (try t = parse_trigger(part))
			{
				self.triggers[a.ordinal].push(t);
			}
			else
			{
				io::eprintfn("bindings: ignoring invalid trigger '%s' for %s", part, a.name);
			}
		}
	};
}

fn void Bindings.set_defaults(&self)
{
	foreach (a : Action::values) self.set_from_string(a, a.default_keys);
}

fn void Bindings.add(&self, Action a, Trigger t)
{
	foreach (&existing : self.triggers[a.ordinal])
	{
		if (existing.same(&t))
		{
			t.free();
			return;
		}
	}
	self.triggers[a.ordinal].push(t);
}

fn void Bindings.remove(&self, Action a, sz index)
{
	List{Trigger}* l = &self.triggers[a.ordinal];
	if (index >= l.len()) return;
	(*l)[index].free();
	l.remove_at(index);
}

<* Other actions that share this trigger and can be active at the same time (for conflict highlighting). *>
fn int Bindings.conflicts(&self, Action a, Trigger* t)
{
	int n = 0;
	foreach (b : Action::values)
	{
		if (b == a || !a.context.overlaps(b.context)) continue;
		foreach (&o : self.triggers[b.ordinal])
		{
			if (o.same(t)) n++;
		}
	}
	return n;
}

fn String bindings_path(Allocator allocator, String config_dir) => paths::join(allocator, config_dir, "bindings.ini");

<* Loads bindings.ini; actions missing from the file keep their defaults, empty values mean "unbound". *>
fn void Bindings.load(&self, String config_dir)
{
	self.set_defaults();
	IniDoc doc;
	@pool()
	{
		if (catch doc.load(bindings_path(tmem, config_dir))) return;
	};
	defer doc.free();
	foreach (a : Action::values)
	{
		if (try v = doc.get("bindings", a.name)) self.set_from_string(a, v);
	}
}

fn void? Bindings.save(&self, String config_dir)
{
	IniDoc doc;
	doc.init();
	defer doc.free();
	doc.set_comment("bindings", "Triggers: key:[Shift+][Ctrl+][Alt+][Super+]Name   mouse:[mods+]4-8 (side buttons)   midi:\"device\"|*:chN|*:note|cc|program:number\nSeveral triggers are separated by commas; an empty value means unbound.");
	@pool()
	{
		foreach (a : Action::values)
		{
			DString v;
			v.tinit();
			foreach (i, &t : self.triggers[a.ordinal])
			{
				if (i > 0) v.append(", ");
				v.append(t.to_string());
			}
			doc.set("bindings", a.name, v.str_view());
		}
		doc.save(bindings_path(tmem, config_dir))!;
	};
}

// ---------------------------------------------------------------------------------------------
// Matching

<* Actions whose key repeats while held. *>
fn bool repeats(Action a)
{
	switch (a)
	{
		case TEMPO_UP: case TEMPO_DOWN: case PREV_BAR: case NEXT_BAR:
		case NAV_UP: case NAV_DOWN: case NAV_LEFT: case NAV_RIGHT: case NAV_NEXT: case NAV_PREV:
		case SEARCH_FORWARD: case SEARCH_BACKWARD:
			return true;
		default:
			return false;
	}
}

fn bool Bindings.active(&self, Action a) => a.context == GLOBAL || a.context == self.context;

<*
 Whether trigger t of action a fires now: those of active actions; with play_below (D214, the control bar open
 from the keyboard) also a PLAY action's trigger that no MENU action uses (the menu wins where they share one).
*>
fn bool Bindings.live(&self, Action a, Trigger* t)
{
	if (self.active(a)) return true;
	if (!self.play_below || self.context != MENU || a.context != PLAY) return false;
	foreach (m : Action::values)
	{
		if (m.context != MENU) continue;
		foreach (&o : self.triggers[m.ordinal]) if (o.same(t)) return false;
	}
	return true;
}

<* Whether this key with these modifiers is one of the action's triggers. *>
fn bool Bindings.key_matches(&self, Action a, int key, int mods)
{
	foreach (&t : self.triggers[a.ordinal])
	{
		if (t.kind == KEY && t.key == key && t.mods == (mods & MOD_MASK)) return true;
	}
	return false;
}

<* Feeds a GLFW key event; fired actions are appended to `fired`. Returns true if it matched a binding. *>
fn bool Bindings.handle_key(&self, int key, int action, int mods)
{
	if (action == (int)glfw::RELEASE)
	{
		// Released with any modifiers (they may have been let go first).
		foreach (a : Action::values)
		{
			foreach (&t : self.triggers[a.ordinal]) if (t.kind == KEY && t.key == key) self.held[a.ordinal] = false;
		}
		return false;
	}
	if (action != (int)glfw::PRESS && action != (int)glfw::REPEAT) return false;
	mods &= MOD_MASK;
	bool matched = false;
	foreach (a : Action::values)
	{
		foreach (&t : self.triggers[a.ordinal])
		{
			if (t.kind != KEY || t.key != key || t.mods != mods || !self.live(a, t)) continue;
			matched = true;
			if (action == (int)glfw::PRESS)
			{
				self.held[a.ordinal] = true;
				self.fired.push(a);
			}
			else if (repeats(a))
			{
				self.fired.push(a);
			}
		}
	}
	return matched;
}

<* D320: a mouse button event (GLFW button, PRESS / RELEASE, mods); like handle_key. True if it matched a binding. *>
fn bool Bindings.handle_mouse(&self, int button, int action, int mods)
{
	if (button < FIRST_MOUSE_BUTTON || button > LAST_MOUSE_BUTTON) return false;
	if (action == (int)glfw::RELEASE)
	{
		foreach (a : Action::values)
		{
			foreach (&t : self.triggers[a.ordinal]) if (t.kind == MOUSE && t.key == button) self.held[a.ordinal] = false;
		}
		return false;
	}
	if (action != (int)glfw::PRESS) return false;
	mods &= MOD_MASK;
	bool matched = false;
	foreach (a : Action::values)
	{
		foreach (&t : self.triggers[a.ordinal])
		{
			if (t.kind != MOUSE || t.key != button || t.mods != mods || !self.live(a, t)) continue;
			matched = true;
			self.held[a.ordinal] = true;
			self.fired.push(a);
		}
	}
	return matched;
}

fn bool device_matches(Trigger* t, String device) @private => t.device.len == 0 || t.device == device;
fn bool channel_matches(Trigger* t, int ch) @private => t.channel < 0 || t.channel == ch;

<*
 Feeds a MIDI event from `device` (full port name). Fires actions on note-on, controller press (value
 crossing 64 upwards, the way MIDI buttons send 127/0) and program change. Returns true if the event belongs
 to a binding and must not count as playing (D16).
*>
fn bool Bindings.handle_midi(&self, MidiEvent* ev, String device)
{
	bool consumed = false;
	char prev_cc = 0;
	ulong cc_key;
	if (ev.kind == CONTROL)
	{
		cc_key = fnv64a::hash(device) ^ ((ulong)ev.channel << 8 | ev.data1);
		prev_cc = self.cc_state.get(cc_key) ?? 0;
		self.cc_state[cc_key] = ev.data2;
	}
	foreach (a : Action::values)
	{
		foreach (&t : self.triggers[a.ordinal])
		{
			if (t.kind == KEY || t.kind == MOUSE || !device_matches(t, device) || !channel_matches(t, ev.channel)) continue;
			// Letting go always counts (the context may have changed since the press).
			if (t.kind == MIDI_NOTE && ev.is_note_off() && ev.data1 == t.number) self.held[a.ordinal] = false;
			if (t.kind == MIDI_CC && ev.kind == CONTROL && ev.data1 == t.number && ev.data2 < 64) self.held[a.ordinal] = false;
			if (!self.live(a, t)) continue;
			switch (t.kind)
			{
				case MIDI_NOTE:
					if ((ev.kind != NOTE_ON && ev.kind != NOTE_OFF) || ev.data1 != t.number) break;
					consumed = true;
					if (ev.is_note_on())
					{
						self.held[a.ordinal] = true;
						self.fired.push(a);
					}
				case MIDI_CC:
					if (ev.kind != CONTROL || ev.data1 != t.number) break;
					consumed = true;
					if (ev.data2 >= 64) self.held[a.ordinal] = true;
					if (prev_cc < 64 && ev.data2 >= 64) self.fired.push(a);
				case MIDI_PROGRAM:
					if (ev.kind != PROGRAM || ev.data1 != t.number) break;
					consumed = true;
					self.fired.push(a);
				case MIDI_SYSEX:
					if (ev.kind != SYSEX || ev.sysex_len != t.sysex.len || (String)ev.sysex_bytes() != (String)t.sysex) break;
					consumed = true;
					self.fired.push(a);
				default:
					break;
			}
		}
	}
	return consumed;
}

<* Bitmap of notes bound on each channel (bit = channel * 128 + note), for keeping them away from the synth. *>
fn void Bindings.bound_notes(&self, ulong[32]* bits)
{
	*bits = {};
	foreach (a : Action::values)
	{
		// D114: a note bound to a menu action plays normally while playing.
		foreach (&t : self.triggers[a.ordinal])
		{
			if (t.kind != MIDI_NOTE || !self.live(a, t)) continue;
			for (int ch = 0; ch < 16; ch++)
			{
				if (t.channel >= 0 && t.channel != ch) continue;
				int bit = ch * 128 + t.number;
				(*bits)[bit / 64] |= 1UL << (bit % 64);
			}
		}
	}
}

<* Builds a trigger from a captured MIDI event (binding editor). null result kind = not bindable. *>
fn Trigger? trigger_from_midi(MidiEvent* ev, String device)
{
	if (ev.kind == SYSEX)
	{
		// Only messages short enough to be kept whole can be bound (button messages are; dumps are not).
		if (ev.sysex_len > midi::SYSEX_MAX) return BAD_TRIGGER~;
		Trigger t = { .kind = MIDI_SYSEX, .channel = -1, .sysex = copy_bytes(ev.sysex_bytes()) };
		if (device.len) t.device = device.copy(mem);
		return t;
	}
	Trigger t = { .channel = ev.channel, .number = ev.data1 };
	switch
	{
		case ev.is_note_on(): t.kind = MIDI_NOTE;
		case ev.kind == CONTROL && ev.data2 >= 64: t.kind = MIDI_CC;
		case ev.kind == PROGRAM: t.kind = MIDI_PROGRAM;
		default: return BAD_TRIGGER~;
	}
	if (device.len) t.device = device.copy(mem);
	return t;
}
