// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::bind_test;
import mtrain::bind, mtrain::midi, mtrain::store::paths, glfw;
import std::io, std::io::path;

fn void trigger_text_roundtrip() @test
{
	String[8] samples = {
		"key:Space", "key:Shift+Left", "key:Ctrl+Alt+F12", "key:LeftBracket", "key:7",
		"midi:\"Launchkey MK4 49:Launchkey MK4 49 DAW In\":ch16:cc:115",
		"midi:*:*:note:21", "midi:\"Weird, name\":ch10:program:5",
	};
	foreach (s : samples)
	{
		Trigger t = bind::parse_trigger(s)!!;
		defer t.free();
		assert(t.to_string() == s, "%s -> %s", s, t.to_string());
	}
	Trigger lk = bind::parse_trigger("midi:\"Launchkey MK4 49:Launchkey MK4 49 DAW In\":ch16:cc:115")!!;
	defer lk.free();
	assert(lk.device == "Launchkey MK4 49:Launchkey MK4 49 DAW In" && lk.channel == 15 && lk.number == 115);
	assert(bind::parse_trigger("key:a")!!.key == glfw::KEY_A, "case-insensitive letters");
	String[6] bad = { "key:Nope", "key:Hyper+A", "midi:*:ch17:note:1", "midi:*:*:note:200", "midi:x:*:cc:1", "pedal:1" };
	foreach (s : bad) assert(@catch(bind::parse_trigger(s)), "should reject %s", s);
	String[] parts = bind::split_triggers("key:A, midi:\"a, b\":*:cc:1 ,, key:B");
	assert(parts.len == 3 && parts[1] == "midi:\"a, b\":*:cc:1");
}

fn void defaults_follow_the_decisions() @test
{
	Bindings b;
	b.init();
	defer b.free();
	assert(b.triggers[Action.PLAY_PAUSE.ordinal][0].key == glfw::KEY_SPACE);
	assert(b.triggers[Action.CYCLE_HANDS.ordinal][0].key == glfw::KEY_H, "D86: H cycles hands");
	assert(b.triggers[Action.JUMP_SEGMENT_1.ordinal][0].key == glfw::KEY_1, "D86: number keys jump to segments");
	Trigger* prev_bar = &b.triggers[Action.PREV_BAR.ordinal][0];
	assert(prev_bar.key == glfw::KEY_LEFT && prev_bar.mods == glfw::MOD_SHIFT);
	assert(b.triggers[Action.SET_SEGMENT_START.ordinal][0].key == glfw::KEY_LEFT_BRACKET);
	Trigger* fps = &b.triggers[Action.TOGGLE_FPS.ordinal][0];
	assert(fps.key == glfw::KEY_F && fps.mods == glfw::MOD_CONTROL | glfw::MOD_SHIFT, "D109: Ctrl+Shift+F");
	foreach (a : Action::values)
	{
		foreach (&t : b.triggers[a.ordinal]) assert(b.conflicts(a, t) == 0, "default %s conflicts", a.name);
	}
}

fn void keys_match_modifiers_exactly() @test
{
	Bindings b;
	b.init();
	defer b.free();
	b.context = PLAY;
	b.handle_key(glfw::KEY_LEFT, (int)glfw::PRESS, 0);
	b.handle_key(glfw::KEY_LEFT, (int)glfw::PRESS, glfw::MOD_SHIFT);
	b.handle_key(glfw::KEY_LEFT, (int)glfw::PRESS, glfw::MOD_SHIFT | 0x10); // caps lock bit ignored
	assert(b.fired.len() == 3);
	assert(b.fired[0] == PREV_SEGMENT && b.fired[1] == PREV_BAR && b.fired[2] == PREV_BAR);
	b.fired.clear();
	b.handle_key(glfw::KEY_SPACE, (int)glfw::REPEAT, 0);
	b.handle_key(glfw::KEY_UP, (int)glfw::REPEAT, 0);
	b.handle_key(glfw::KEY_SPACE, (int)glfw::RELEASE, 0);
	assert(b.fired.len() == 1 && b.fired[0] == TEMPO_UP, "only tempo/bar actions repeat");
}

fn void menu_and_play_contexts() @test
{
	Bindings b;
	b.init();
	defer b.free();
	assert(b.context == MENU, "no play modes yet: menus");
	// D98: arrows, vim h/j/k/l and Emacs Ctrl+B/N/P/F navigate; Tab/Shift+Tab; Enter/Space confirm; Ctrl+S/R search.
	int[*] keys = { glfw::KEY_DOWN, glfw::KEY_J, glfw::KEY_N, glfw::KEY_H, glfw::KEY_F, glfw::KEY_TAB, glfw::KEY_TAB,
	                glfw::KEY_SPACE, glfw::KEY_R, glfw::KEY_L };
	int[*] mods = { 0, 0, glfw::MOD_CONTROL, 0, glfw::MOD_CONTROL, 0, glfw::MOD_SHIFT, 0, glfw::MOD_CONTROL, 0 };
	Action[*] want = { NAV_DOWN, NAV_DOWN, NAV_DOWN, NAV_LEFT, NAV_RIGHT, NAV_NEXT, NAV_PREV, NAV_CONFIRM, SEARCH_BACKWARD, NAV_RIGHT };
	foreach (i, k : keys) b.handle_key(k, (int)glfw::PRESS, mods[i]);
	assert(b.fired.len() == want.len, "D100: play-mode actions (H hands, L loop, Space play) stay quiet in menus");
	foreach (i, a : want) assert(b.fired[i] == a, "%d: %s", i, b.fired[i].name);
	b.fired.clear();
	b.handle_key(glfw::KEY_J, (int)glfw::REPEAT, 0);
	assert(b.fired.len() == 1, "navigation repeats while held");
	b.fired.clear();
	b.context = PLAY;
	b.handle_key(glfw::KEY_H, (int)glfw::PRESS, 0);
	b.handle_key(glfw::KEY_ESCAPE, (int)glfw::PRESS, 0);
	assert(b.fired.len() == 2 && b.fired[0] == CYCLE_HANDS && b.fired[1] == PAUSE_BACK, "global actions work in both");
	// H is both "navigate left" and "cycle hands", but they are never active together: not a conflict.
	assert(b.conflicts(NAV_LEFT, &b.triggers[Action.NAV_LEFT.ordinal][1]) == 0);
	b.set_from_string(TOGGLE_FULLSCREEN, "key:J");
	assert(b.conflicts(NAV_DOWN, &b.triggers[Action.NAV_DOWN.ordinal][1]) == 1, "global vs menu is a conflict");
}

fn void key_matches_follows_rebinding() @test
{
	Bindings b;
	b.init();
	defer b.free();
	assert(b.key_matches(PAUSE_BACK, glfw::KEY_ESCAPE, 0));
	b.set_from_string(PAUSE_BACK, "key:Ctrl+G, midi:*:*:note:52");
	assert(!b.key_matches(PAUSE_BACK, glfw::KEY_ESCAPE, 0));
	assert(b.key_matches(PAUSE_BACK, glfw::KEY_G, glfw::MOD_CONTROL | 0x10), "caps lock bit ignored");
	assert(!b.key_matches(PAUSE_BACK, glfw::KEY_G, 0));
}

<* D212/D214: the control bar opened with Enter takes the menu keys; play keys the menu doesn't use still work. *>
fn void control_bar_keys() @test
{
	Bindings b;
	b.init();
	defer b.free();
	b.context = PLAY;
	b.handle_key(glfw::KEY_ENTER, (int)glfw::PRESS, 0);
	assert(b.fired.len() == 1 && b.fired[0] == CONTROL_BAR, "Enter opens the control bar while playing");
	b.fired.clear();
	b.context = MENU;
	b.play_below = true;
	int[*] keys = { glfw::KEY_SPACE, glfw::KEY_UP, glfw::KEY_LEFT, glfw::KEY_H, glfw::KEY_L, glfw::KEY_ENTER,
	                glfw::KEY_R, glfw::KEY_M, glfw::KEY_3, glfw::KEY_LEFT_BRACKET, glfw::KEY_S, glfw::KEY_LEFT };
	int[*] mods = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, glfw::MOD_SHIFT };
	Action[*] want = { NAV_CONFIRM, NAV_UP, NAV_LEFT, NAV_LEFT, NAV_RIGHT, NAV_CONFIRM,
	                   RESTART, METRONOME_TOGGLE, JUMP_SEGMENT_3, SET_SEGMENT_START, SAVE_LOOP_AS_SEGMENT, PREV_BAR };
	foreach (i, k : keys) b.handle_key(k, (int)glfw::PRESS, mods[i]);
	assert(b.fired.len() == want.len, "fired %d", b.fired.len());
	foreach (i, a : want) assert(b.fired[i] == a, "%d: %s", i, b.fired[i].name);
	// A piano key bound to a play action stays an action (and silent) while the bar is open; one bound to the
	// same note as a menu action belongs to the menu.
	b.set_from_string(RESTART, "midi:*:ch1:note:50");
	b.set_from_string(CYCLE_HANDS, "midi:*:ch1:note:52");
	b.set_from_string(NAV_DOWN, "midi:*:ch1:note:52");
	ulong[32] bits;
	b.bound_notes(&bits);
	assert(note_blocked(&bits, 0, 50) && note_blocked(&bits, 0, 52));
	b.fired.clear();
	MidiEvent restart = { .kind = NOTE_ON, .channel = 0, .data1 = 50, .data2 = 90 };
	MidiEvent shared = { .kind = NOTE_ON, .channel = 0, .data1 = 52, .data2 = 90 };
	assert(b.handle_midi(&restart, "dev") && b.handle_midi(&shared, "dev"));
	assert(b.fired.len() == 2 && b.fired[0] == RESTART && b.fired[1] == NAV_DOWN, "the menu wins a shared note");
	b.play_below = false;
	b.fired.clear();
	b.handle_key(glfw::KEY_R, (int)glfw::PRESS, 0);
	assert(b.fired.len() == 0, "D100: other menus keep play keys quiet");
}

<* D234: an action held down (hold R to retry) by key or note, until let go (with any modifiers). *>
fn void held_actions() @test
{
	Bindings b;
	b.init();
	defer b.free();
	b.context = PLAY;
	b.handle_key(glfw::KEY_R, (int)glfw::PRESS, 0);
	assert(b.is_held(RESTART) && b.fired.len() == 1);
	b.handle_key(glfw::KEY_R, (int)glfw::REPEAT, 0);
	assert(b.is_held(RESTART) && b.fired.len() == 1, "held, fired once");
	b.handle_key(glfw::KEY_R, (int)glfw::RELEASE, glfw::MOD_SHIFT);
	assert(!b.is_held(RESTART));
	b.set_from_string(RESTART, "midi:*:*:note:21");
	MidiEvent on = { .kind = NOTE_ON, .channel = 0, .data1 = 21, .data2 = 80 };
	MidiEvent off = { .kind = NOTE_ON, .channel = 0, .data1 = 21, .data2 = 0 };
	b.handle_midi(&on, "dev");
	assert(b.is_held(RESTART));
	b.context = MENU; // let go after the context changed
	b.handle_midi(&off, "dev");
	assert(!b.is_held(RESTART));
}

fn void midi_notes_cc_and_program() @test
{
	Bindings b;
	b.init();
	defer b.free();
	b.context = PLAY;
	String dev = "Launchkey MK4 49:Launchkey MK4 49 MIDI In";
	b.set_from_string(RESTART, "midi:*:ch10:note:36");
	b.set_from_string(PLAY_PAUSE, "midi:\"Launchkey MK4 49:Launchkey MK4 49 DAW In\":ch16:cc:115");
	b.set_from_string(METRONOME_TOGGLE, "midi:*:*:program:3");
	MidiEvent pad = { .kind = NOTE_ON, .channel = 9, .data1 = 36, .data2 = 100 };
	assert(b.handle_midi(&pad, dev), "bound pad consumed");
	MidiEvent pad_off = { .kind = NOTE_OFF, .channel = 9, .data1 = 36 };
	assert(b.handle_midi(&pad_off, dev), "its note-off is consumed too");
	MidiEvent key = { .kind = NOTE_ON, .channel = 0, .data1 = 36, .data2 = 100 };
	assert(!b.handle_midi(&key, dev), "same note on another channel still plays");
	assert(b.fired.len() == 1 && b.fired[0] == RESTART);
	b.fired.clear();
	String daw = "Launchkey MK4 49:Launchkey MK4 49 DAW In";
	MidiEvent press = { .kind = CONTROL, .channel = 15, .data1 = 115, .data2 = 127 };
	MidiEvent release = { .kind = CONTROL, .channel = 15, .data1 = 115, .data2 = 0 };
	assert(b.handle_midi(&press, daw));
	assert(b.handle_midi(&press, daw), "held: consumed but no second press");
	assert(b.handle_midi(&release, daw));
	assert(b.handle_midi(&press, daw));
	assert(!b.handle_midi(&press, dev), "other device does not match");
	assert(b.fired.len() == 2 && b.fired[0] == PLAY_PAUSE && b.fired[1] == PLAY_PAUSE);
	b.fired.clear();
	MidiEvent prog = { .kind = PROGRAM, .channel = 4, .data1 = 3 };
	assert(b.handle_midi(&prog, dev) && b.fired.len() == 1 && b.fired[0] == METRONOME_TOGGLE);
	ulong[32] bits;
	b.bound_notes(&bits);
	int bit = 9 * 128 + 36;
	assert((bits[bit / 64] >> (bit % 64)) & 1 == 1);
	int other = 0 * 128 + 36;
	assert((bits[other / 64] >> (other % 64)) & 1 == 0);
}

fn void capture_and_persist() @test
{
	String dir = "build/test-tmp/bindings";
	if (file::is_dir(dir)) (void)path::rmtree(path::tnew(dir)!!);
	paths::ensure_dir(dir)!!;
	Bindings b;
	b.init();
	defer b.free();
	MidiEvent ev = { .kind = CONTROL, .channel = 15, .data1 = 104, .data2 = 127 };
	Trigger t = bind::trigger_from_midi(&ev, "Pad:Port")!!;
	b.add(NEXT_SEGMENT, t);
	b.add(NEXT_SEGMENT, bind::parse_trigger("midi:\"Pad:Port\":ch16:cc:104")!!); // duplicate ignored
	MidiEvent low = { .kind = CONTROL, .data1 = 1, .data2 = 10 };
	assert(@catch(bind::trigger_from_midi(&low, "")), "a released controller is not a press");
	b.set_from_string(CYCLE_HANDS, "");
	b.save(dir)!!;
	Bindings c;
	c.init();
	defer c.free();
	c.load(dir);
	assert(c.triggers[Action.NEXT_SEGMENT.ordinal].len() == 2);
	assert(c.triggers[Action.NEXT_SEGMENT.ordinal][1].device == "Pad:Port");
	assert(c.triggers[Action.CYCLE_HANDS.ordinal].len() == 0, "empty value = unbound");
	assert(c.triggers[Action.PLAY_PAUSE.ordinal][0].key == glfw::KEY_SPACE);
	c.remove(NEXT_SEGMENT, 0);
	assert(c.triggers[Action.NEXT_SEGMENT.ordinal].len() == 1);
}

fn bool note_blocked(ulong[32]* bits, int channel, int note)
{
	int bit = channel * 128 + note;
	return ((*bits)[bit / 64] >> (bit % 64)) & 1 != 0;
}

fn void bound_notes_follow_the_context() @test
{
	Bindings b;
	b.init();
	defer b.free();
	b.set_from_string(NAV_DOWN, "midi:*:ch1:note:48");  // menu action
	b.set_from_string(RESTART, "midi:*:ch1:note:50");   // play action
	b.set_from_string(PAUSE_BACK, "midi:*:*:note:52");  // global action
	ulong[32] bits;
	b.bound_notes(&bits);
	assert(note_blocked(&bits, 0, 48) && !note_blocked(&bits, 0, 50) && note_blocked(&bits, 5, 52), "D114: menus");
	MidiEvent restart = { .kind = NOTE_ON, .channel = 0, .data1 = 50, .data2 = 90 };
	assert(!b.handle_midi(&restart, "dev"), "a key bound to a play action counts as playing in menus");
	b.context = PLAY;
	b.bound_notes(&bits);
	assert(!note_blocked(&bits, 0, 48) && note_blocked(&bits, 0, 50) && note_blocked(&bits, 0, 52), "D114: playing");
	MidiEvent nav = { .kind = NOTE_ON, .channel = 0, .data1 = 48, .data2 = 90 };
	assert(!b.handle_midi(&nav, "dev"), "the navigation key plays normally while playing");
}

fn void sysex_triggers() @test
{
	Bindings b;
	b.init();
	defer b.free();
	// D118: format, parsing, description.
	b.set_from_string(RESTART, "midi:\"Launchkey MK4 49:Launchkey MK4 49 DAW In\":sysex:F0002029021401F7");
	assert(b.triggers[Action.RESTART.ordinal].len() == 1);
	Trigger* t = &b.triggers[Action.RESTART.ordinal][0];
	assert(t.kind == MIDI_SYSEX && t.sysex.len == 8 && t.channel == -1);
	assert(t.to_string() == "midi:\"Launchkey MK4 49:Launchkey MK4 49 DAW In\":sysex:F0002029021401F7", "%s", t.to_string());
	assert(t.describe() == "Launchkey MK4 49 DAW In sysex F0 00 20 29 02 14 01 F7", "%s", t.describe());
	foreach (bad : (String[*]){ "midi:*:sysex:F00F7", "midi:*:sysex:0102F7", "midi:*:sysex:F001", "midi:*:sysex:F0ZZF7", "midi:*:sysex:" })
	{
		assert(@catch(bind::parse_trigger(bad)), "rejected: %s", bad);
	}
	// Matching is exact: same device, same bytes, same length.
	b.context = PLAY;
	String dev = "Launchkey MK4 49:Launchkey MK4 49 DAW In";
	char[*] msg = { 0xF0, 0x00, 0x20, 0x29, 0x02, 0x14, 0x01, 0xF7 };
	MidiEvent ev = { .kind = SYSEX, .sysex_len = 8 };
	ev.sysex[:8] = msg[..];
	assert(b.handle_midi(&ev, dev) && b.fired.len() == 1 && b.fired[0] == RESTART);
	assert(!b.handle_midi(&ev, "Other:port"), "other device");
	ev.sysex[6] = 0x02;
	assert(!b.handle_midi(&ev, dev), "other bytes");
	// Capturing from an event (binding editor), and messages too long to bind.
	Trigger c = bind::trigger_from_midi(&ev, dev)!!;
	defer c.free();
	assert(c.kind == MIDI_SYSEX && c.sysex.len == 8 && c.sysex[6] == 0x02 && c.device == dev);
	Trigger d = c.copy();
	defer d.free();
	assert(d.same(&c) && d.sysex.ptr != c.sysex.ptr);
	ev.sysex_len = 200;
	assert(@catch(bind::trigger_from_midi(&ev, dev)), "dumps can't be bound");
	// Persisted like any other trigger.
	String dir = "build/test-tmp/bindings-sysex";
	paths::ensure_dir(dir)!!;
	b.save(dir)!!;
	Bindings r;
	r.init();
	defer r.free();
	r.load(dir);
	assert(r.triggers[Action.RESTART.ordinal][0].same(t));
}

<* D320: the mouse's side buttons as triggers: "mouse:4", with modifiers; left, right and middle can't be bound. *>
fn void mouse_side_buttons() @test
{
	Trigger t = bind::parse_trigger("mouse:Ctrl+5")!!;
	assert(t.kind == MOUSE && t.key == glfw::MOUSE_BUTTON_5 && t.mods == glfw::MOD_CONTROL && t.to_string() == "mouse:Ctrl+5");
	assert(bind::parse_trigger("mouse:4")!!.to_string() == "mouse:4");
	foreach (s : (String[3]){ "mouse:1", "mouse:3", "mouse:9" }) assert(@catch(bind::parse_trigger(s)), "should reject %s", s);
	Bindings b;
	b.init();
	defer b.free();
	b.add(PAUSE_BACK, { .kind = MOUSE, .key = glfw::MOUSE_BUTTON_4 });
	assert(!b.handle_mouse(glfw::MOUSE_BUTTON_1, (int)glfw::PRESS, 0), "the left button is the UI's");
	assert(!b.handle_mouse(glfw::MOUSE_BUTTON_4, (int)glfw::PRESS, glfw::MOD_SHIFT), "modifiers match exactly");
	assert(b.handle_mouse(glfw::MOUSE_BUTTON_4, (int)glfw::PRESS, 0) && b.fired.len() == 1 && b.fired[0] == PAUSE_BACK);
	assert(b.held[Action.PAUSE_BACK.ordinal]);
	b.handle_mouse(glfw::MOUSE_BUTTON_4, (int)glfw::RELEASE, 0);
	assert(!b.held[Action.PAUSE_BACK.ordinal]);
	Trigger m = { .kind = MIDI_NOTE, .number = glfw::MOUSE_BUTTON_4 + 0, .channel = -1 };
	assert(!m.same(&b.triggers[Action.PAUSE_BACK.ordinal][^1]), "a MIDI note is no mouse button");
}
