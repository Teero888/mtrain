// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::bind, mtrain::midi, mtrain::i18n, glfw;
import std::io, std::math;

<* Binding editor (step g): every action with its triggers; "+" captures the next key or MIDI message. *>
struct BindingsScreenState
{
	int capturing;         // action ordinal being captured, -1 = none
	double capture_started;
	Action last_fired;
	double last_fired_time;
	bool any_fired;
	String status;
}

fn void BindingsScreenState.note_fired(&self, Action a)
{
	self.last_fired = a;
	self.last_fired_time = gfx::time();
	self.any_fired = true;
}

fn void App.capture_key(&self, InputEvent* ev)
{
	BindingsScreenState* st = &self.bindings_screen;
	if (ev.action != (int)glfw::PRESS || bind::is_modifier_key(ev.key)) return;
	if (ev.key == glfw::KEY_ESCAPE)
	{
		st.capturing = -1; // D115: Esc (with any modifiers) cancels; bind Esc via bindings.ini or MIDI
		return;
	}
	Trigger t = { .kind = KEY, .key = ev.key, .mods = ev.mods & bind::MOD_MASK };
	self.bindings.add((Action)st.capturing, t);
	st.capturing = -1;
	self.update_blocked_notes();
}

<* D320: a side mouse button pressed while capturing. *>
fn void App.capture_mouse(&self, InputEvent* ev)
{
	BindingsScreenState* st = &self.bindings_screen;
	Trigger t = { .kind = MOUSE, .key = ev.key, .mods = ev.mods & bind::MOD_MASK };
	self.bindings.add((Action)st.capturing, t);
	st.capturing = -1;
}

fn void App.capture_midi(&self, MidiEvent* ev, String device)
{
	BindingsScreenState* st = &self.bindings_screen;
	if (try t = bind::trigger_from_midi(ev, device))
	{
		self.bindings.add((Action)st.capturing, t);
		st.capturing = -1;
		self.update_blocked_notes();
	}
}

fn void App.draw_bindings(&self)
{
	Ui* u = &self.ui;
	BindingsScreenState* st = &self.bindings_screen;
	u.background();
	float w = math::min(self.r.view_w - 80, 1200.0f);
	float x = (self.r.view_w - w) / 2;
	float h = self.r.view_h - 100;
	u.begin_panel({ x, 40, w, h }, i18n::tr("bindings.title"));
	String hint = st.capturing >= 0
		? string::tformat(i18n::tr("bindings.capturing"), i18n::tr(((Action)st.capturing).label_key()))
		: i18n::tr("bindings.hint");
	u.label(hint, st.capturing >= 0 ? u.theme.accent : u.theme.text_dim, 15);
	if (st.any_fired && gfx::time() - st.last_fired_time < 2)
	{
		u.label(string::tformat(i18n::tr("bindings.fired"), i18n::tr(st.last_fired.label_key())), u.theme.good, 15);
	}
	else
	{
		u.label(" ", u.theme.text_dim, 15);
	}
	gfx::Rect list = u.next_rect(0, u.fill_h(u.theme.widget_h + u.theme.spacing)); // leaves room for the button row
	u.begin_scroll("bindings-list", list);
	foreach (a : Action::values)
	{
		u.begin_row(u.theme.widget_h);
		gfx::Rect name = u.next_rect(260, u.theme.widget_h);
		u.text_in(&self.fonts.regular, i18n::tr(a.label_key()), name, 17, u.theme.text);
		foreach (i, &t : self.bindings.triggers[a.ordinal])
		{
			String text = t.describe();
			bool conflict = self.bindings.conflicts(a, t) > 0;
			float tw = self.fonts.regular.measure(text, 15) + 24;
			gfx::Rect chip = u.next_rect(tw, u.theme.widget_h);
			ulong id = u.id(string::tformat("chip-%d-%d", a.ordinal, i));
			bool over = u.mouse_over(chip);
			Color bg = conflict ? u.theme.bad.with_alpha(0.35f) : u.theme.panel_hover;
			if (over) bg = bg.mix(u.theme.bad, 0.4f);
			self.r.rounded_rect(chip.shrink(2), 16, bg);
			u.text_in(&self.fonts.regular, text, chip, 15, u.theme.text, 0.5f);
			u.nav_ring(id, chip.shrink(2), 16);
			if (u.clickable(id, chip, text))
			{
				self.bindings.remove(a, i);
				self.update_blocked_notes();
				break;
			}
		}
		bool capturing_this = st.capturing == a.ordinal;
		// "###": the same id for "+" and "...", so the keyboard focus stays on the button while capturing.
		if (u.button(capturing_this ? string::tformat("...###add%d", a.ordinal) : string::tformat("+###add%d", a.ordinal), 44, capturing_this))
		{
			st.capturing = capturing_this ? -1 : a.ordinal;
		}
		u.end_row();
	}
	u.end_scroll(list);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("bindings.save"), 0, true))
	{
		if (catch err = self.bindings.save(self.config_dir))
		{
			io::eprintfn("saving bindings failed: %s", err);
		}
	}
	if (u.button(i18n::tr("bindings.defaults")))
	{
		self.bindings.set_defaults();
		self.update_blocked_notes();
	}
	if (st.capturing >= 0 && u.button(i18n::tr("bindings.cancel"))) st.capturing = -1;
	u.end_row();
	u.end_panel();
}
