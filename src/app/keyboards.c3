// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Playable key range per MIDI keyboard (D195-D202): the keyboard a note came from last is the one played on; its range
 (Settings → Keyboards) decides which notes the player plays in Wait mode (the rest mtrain plays, D196), what the
 keyboard strip shows (D198) and which notes the sheet dims (D197). Set by typing the lowest and highest note
 (D200) or by Detect: the next two notes from that keyboard (D201). The keyboard's octave buttons do not move it
 (D202).
*>
module mtrain::app;
import mtrain::ui, mtrain::gfx, mtrain::midi, mtrain::score, mtrain::i18n;
import std::collections::list, std::math;

<* One keyboard's row in Settings → Keyboards. *>
struct KeyboardRow
{
	String device; // full port name, owned
	DString lo;    // the note name fields (D200)
	DString hi;
}

<* Keyboards seen this run and the range being detected. *>
struct KeyboardsState
{
	bool ready;
	List{KeyboardRow} rows;
	String detect_device; // owned; "" = not detecting
	int detect_step;      // 1: the lowest key next, 2: the highest
	int detect_low;
}

fn void KeyboardsState.free(&self)
{
	if (!self.ready) return;
	foreach (&r : self.rows)
	{
		free(r.device);
		r.lo.free();
		r.hi.free();
	}
	self.rows.free();
	if (self.detect_device.ptr) free(self.detect_device);
	*self = {};
}

fn KeyboardRow* KeyboardsState.row(&self, String device)
{
	if (!self.ready)
	{
		self.rows.init(mem);
		self.ready = true;
	}
	foreach (&r : self.rows) if (r.device == device) return r;
	KeyboardRow r = { .device = device.copy(mem) };
	r.lo.init(mem);
	r.hi.init(mem);
	self.rows.push(r);
	return &self.rows[^1];
}

<* D195: the range of the keyboard played on (lo..hi); false when it has none (all keys are playable). *>
fn bool App.key_range(&self, int* lo, int* hi) => self.settings.key_range(self.settings.last_keyboard, lo, hi);

<*
 A note-on from a MIDI keyboard: it becomes the keyboard played on. Returns true when Detect (D201) took it (it then
 does nothing else).
*>
fn bool App.keyboard_note(&self, MidiEvent* ev, String device)
{
	KeyboardsState* k = &self.keyboards;
	if (!ev.is_note_on() || !device.len) return false;
	if (self.settings.last_keyboard != device)
	{
		free(self.settings.last_keyboard);
		self.settings.last_keyboard = device.copy(mem);
	}
	(void)k.row(device);
	if (k.detect_step == 0 || self.screen != SETTINGS || k.detect_device != device) return false;
	if (k.detect_step == 1)
	{
		k.detect_low = ev.data1;
		k.detect_step = 2;
		return true;
	}
	self.settings.set_key_range(device, k.detect_low, ev.data1);
	k.detect_step = 0;
	self.keyboard_fields(device, true);
	return true;
}

<* A note as the interface's language names it (D282); settings.ini keeps the international names. *>
fn String shown_note(int midi) => i18n::midi_note(midi, score::note_name(midi, tmem));

<* A typed note: the language's name, else an international one ("C#2", "Bb0"). *>
fn int? typed_note(String s)
{
	if (try n = i18n::parse_midi_note(s)) return n;
	return score::parse_note_name(s);
}

<* Puts the range into a keyboard's fields (unless one is being edited, or `force`). *>
fn void App.keyboard_fields(&self, String device, bool force = false)
{
	KeyboardRow* r = self.keyboards.row(device);
	int lo;
	int hi;
	bool has = self.settings.key_range(device, &lo, &hi);
	foreach (i, d : (DString*[2]){ &r.lo, &r.hi })
	{
		if (!force && self.ui.focus == self.ui.id(string::tformat("##key-%s-%s", i == 0 ? "lo" : "hi", device))) continue;
		d.clear();
		if (has) d.append(shown_note(i == 0 ? lo : hi));
	}
}

<* Settings → Keyboards (D199): each keyboard seen or with a range: lowest and highest note, Detect, All keys. *>
fn void App.draw_keyboards_section(&self)
{
	Ui* u = &self.ui;
	KeyboardsState* k = &self.keyboards;
	u.space(8);
	u.label(i18n::tr("settings.keyboards"), u.theme.text_dim, 15);
	foreach (d : self.settings.ranged_keyboards(tmem)) (void)k.row(d);
	if (!k.ready || k.rows.len() == 0)
	{
		u.label(i18n::tr("settings.keyboards_none"), u.theme.text_dim, 14);
		return;
	}
	foreach (&r : k.rows)
	{
		String device = r.device;
		self.keyboard_fields(device);
		bool played_on = device == self.settings.last_keyboard;
		u.label(played_on ? string::tformat("%s  ·  %s", device, i18n::tr("settings.keyboard_active")) : device,
		        played_on ? u.theme.text : u.theme.text_dim, 14);
		int lo;
		int hi;
		bool has = self.settings.key_range(device, &lo, &hi);
		u.begin_row(u.theme.widget_h);
		foreach (i, d : (DString*[2]){ &r.lo, &r.hi })
		{
			String label = i18n::tr(i == 0 ? "settings.key_lowest" : "settings.key_highest");
			gfx::Rect lr = u.next_rect(self.fonts.regular.measure(label, 15) + 4, u.theme.widget_h);
			u.text_in(&self.fonts.regular, label, lr, 15, u.theme.text_dim);
			Layout* l = u.layout();
			u.push_layout({ l.x, l.y, 72, u.theme.widget_h });
			String id = string::tformat("##key-%s-%s", i == 0 ? "lo" : "hi", device);
			if (u.text_input(id, d, i == 0 ? "A0" : "C8"))
			{
				// A valid name applies at once; the other end stays (all keys up to C8 / down to A0 when unset).
				if (try n = typed_note(d.str_view()))
				{
					int a = has ? lo : 21;
					int b = has ? hi : 108;
					if (i == 0) { a = n; } else { b = n; }
					self.settings.set_key_range(device, a, b);
				}
			}
			u.pop_layout();
		}
		bool detecting = k.detect_step > 0 && k.detect_device == device;
		if (u.button(string::tformat("%s##detect-%s", i18n::tr("settings.key_detect"), device), 0, detecting))
		{
			if (k.detect_device.ptr) free(k.detect_device);
			k.detect_device = device.copy(mem);
			k.detect_step = detecting ? 0 : 1;
		}
		if (u.button(string::tformat("%s##allkeys-%s", i18n::tr("settings.key_all"), device), 0, false, !has))
		{
			self.settings.set_key_range(device, -1, -1);
			self.keyboard_fields(device, true);
		}
		u.end_row();
		String info;
		Color c = u.theme.text_dim;
		if (detecting)
		{
			info = i18n::tr(k.detect_step == 1 ? "settings.detect_lowest" : "settings.detect_highest");
			c = u.theme.accent;
		}
		else if (has)
		{
			info = string::tformat(i18n::tr("settings.key_range_info"), shown_note(lo), shown_note(hi), hi - lo + 1);
		}
		else
		{
			info = i18n::tr("settings.key_range_all");
		}
		u.label(info, c, 14);
	}
}
