// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The calibration wizard (D19, D72, D262, D263; milestone 3 step 4), started from Settings → Timing. Two parts in a
 row, each about 30 s at 100 bpm after four beats to settle in, either can be skipped:
   1. tap any piano key along with clicks: the median error is the audio/input offset (judging takes it off, D19);
   2. tap along with a flashing circle, no sound: the median error is the visual offset.
 The results at the end, Save or Cancel. Taps are piano keys (their MIDI timestamps on the audio clock); they make no
 sound during a part (D393): heard late, they would pull the taps off the click or the flash.
 The play screen draws the sheet ahead by the visual offset less the audio offset (play_view_pos).
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::play, mtrain::i18n, mtrain::midi, mtrain::audio;
import std::math, std::collections::list;

enum CalStep : char
{
	INTRO,
	AUDIO,
	VISUAL,
	DONE,
}

const String CAL_START = "###cal-start";
const String CAL_SAVE = "###cal-save";
const double CAL_FLASH = 0.09; // seconds the circle stays lit on each beat

struct Calibration
{
	CalStep step;
	double start;        // audio-clock time of beat 0 of the part
	int scheduled;       // the audio part's clicks sent so far
	int beats;           // counted beats per part (CAL_BEATS; fewer for the self-test bot)
	List{double} errs;   // the part's taps: their error to the nearest beat (seconds)
	bool has_audio;      // results (in ms), when there were enough taps
	double audio_ms;
	double audio_spread;
	int audio_taps;
	bool has_visual;
	double visual_ms;
	double visual_spread;
	int visual_taps;
}

fn void App.cal_open(&self)
{
	Calibration* c = &self.calib;
	c.step = INTRO;
	c.beats = self.opt.cal_bot ? 16 : play::CAL_BEATS;
	c.has_audio = false;
	c.has_visual = false;
	self.screen = CALIBRATE;
	self.ui.nav_focus = self.ui.id(CAL_START);
}

fn void App.cal_begin(&self, CalStep step)
{
	Calibration* c = &self.calib;
	c.step = step;
	c.errs.clear();
	c.scheduled = 0;
	c.start = self.play_now() + 1.0; // the first beat a second from now
}

<* A part is running: taps are measured, the keys are silent (D393). *>
fn bool App.cal_measuring(&self) => self.screen == CALIBRATE && (self.calib.step == AUDIO || self.calib.step == VISUAL);

fn double App.cal_end(&self) => self.calib.start + (double)(play::CAL_LEAD_BEATS + self.calib.beats) * play::CAL_BEAT;

<* The part is over (skip: its taps don't count): its result, then the next part or the results. *>
fn void App.cal_next(&self, bool skip = false)
{
	Calibration* c = &self.calib;
	double median;
	double spread;
	bool ok = !skip && play::calibration_result(c.errs.array_view(), &median, &spread);
	if (self.audio) self.audio.clear_scheduled();
	if (c.step == AUDIO)
	{
		c.has_audio = ok;
		c.audio_ms = median * 1000;
		c.audio_spread = spread * 1000;
		c.audio_taps = (int)c.errs.len();
		self.cal_begin(VISUAL);
		return;
	}
	c.has_visual = ok;
	c.visual_ms = median * 1000;
	c.visual_spread = spread * 1000;
	c.visual_taps = (int)c.errs.len();
	c.step = DONE;
	self.ui.nav_focus = self.ui.id(CAL_SAVE);
}

<* Esc or Cancel: back to Settings, nothing changed. *>
fn void App.cal_cancel(&self)
{
	if (self.audio) self.audio.clear_scheduled();
	self.calib.step = INTRO;
	self.screen = SETTINGS;
}

<* Save: the measured offsets into the settings (written with the others, D120). *>
fn void App.cal_save(&self)
{
	Calibration* c = &self.calib;
	if (c.has_audio) self.settings.audio_offset_ms = (float)math::round(c.audio_ms);
	if (c.has_visual) self.settings.visual_offset_ms = (float)math::round(c.visual_ms);
	self.cal_cancel();
}

<* A piano key during a part: a tap (the four beats to settle in don't count). *>
fn void App.cal_midi(&self, MidiEvent* ev)
{
	Calibration* c = &self.calib;
	if (!ev.is_note_on()) return;
	double t = self.play_now();
	if (self.audio && self.audio.clock.sample_rate > 0 && ev.time_ns > 0)
	{
		t = self.audio.clock.frames_at(ev.time_ns) / (double)self.audio.clock.sample_rate;
	}
	self.cal_tap(t);
}

<* A tap at audio-clock time t. *>
fn void App.cal_tap(&self, double t)
{
	Calibration* c = &self.calib;
	if (c.step != AUDIO && c.step != VISUAL) return;
	if (t < c.start + ((double)play::CAL_LEAD_BEATS - 0.5) * play::CAL_BEAT || t > self.cal_end() + play::CAL_BEAT / 2) return;
	c.errs.push(play::beat_error(t, c.start, play::CAL_BEAT));
}

fn void App.draw_calibrate(&self)
{
	Ui* u = &self.ui;
	Calibration* c = &self.calib;
	Theme* t = &u.theme;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	double now = self.play_now();
	if (self.opt.cal_bot) self.cal_bot_step(now);
	// The clicks of the audio part, sent a little ahead (sample-accurate).
	if (c.step == AUDIO && self.audio)
	{
		Audio* a = self.audio;
		while (c.scheduled < play::CAL_LEAD_BEATS + c.beats && c.start + c.scheduled * play::CAL_BEAT < now + 0.3)
		{
			double at = c.start + c.scheduled * play::CAL_BEAT;
			a.schedule({ .kind = CLICK, .a = c.scheduled % 4 == 0 ? (char)1 : (char)0 }, (ulong)(at * a.sample_rate));
			c.scheduled++;
		}
	}
	if ((c.step == AUDIO || c.step == VISUAL) && now > self.cal_end() + play::CAL_BEAT) self.cal_next();

	float ph = c.step == AUDIO || c.step == VISUAL ? 460.0f : 300.0f;
	gfx::Rect panel = centred(w, h, math::min(w - 80, 720.0f), math::min(h - 80, ph));
	u.begin_panel(panel, i18n::tr("cal.title"));
	switch (c.step)
	{
		case INTRO:
			u.label(i18n::tr("cal.intro1"), t.text);
			u.label(i18n::tr("cal.intro2"), t.text);
			u.label(i18n::tr("cal.intro3"), t.text_dim, 15);
			u.label(i18n::tr("cal.intro4"), t.text_dim, 15);
			u.space(12);
			u.begin_row(t.widget_h);
			if (u.button(string::tformat("%s%s", i18n::tr("cal.start"), CAL_START), 160, true)) self.cal_begin(AUDIO);
			if (u.button(i18n::tr("cal.cancel"), 0)) self.cal_cancel();
			u.end_row();
		case AUDIO:
		case VISUAL:
			bool audio = c.step == AUDIO;
			u.label(i18n::tr(audio ? "cal.part_audio" : "cal.part_visual"), t.text);
			double beats = (now - c.start) / play::CAL_BEAT;
			String status = beats < play::CAL_LEAD_BEATS ? i18n::tr("cal.settle") : string::tformat(i18n::tr("cal.taps"), c.errs.len());
			u.label(status, t.text_dim, 15);
			// The flash (visual part): lit for a moment from each beat on (on the audio clock).
			gfx::Rect area = u.next_rect(0, math::max(u.layout().area.bottom() - u.layout().y - t.widget_h * 2 - 24, 80.0f));
			if (!audio)
			{
				double since = beats >= 0 ? (beats - math::floor(beats)) * play::CAL_BEAT : 1;
				bool lit = beats >= 0 && since < CAL_FLASH;
				float rad = math::min(area.h, area.w) * 0.3f;
				float cx = area.x + area.w / 2;
				float cy = area.y + area.h / 2;
				self.r.rounded_rect({ cx - rad, cy - rad, 2 * rad, 2 * rad }, rad, lit ? t.text : t.well);
			}
			// Progress through the part.
			float k = (float)math::clamp((now - c.start) / (self.cal_end() - c.start), 0.0, 1.0);
			gfx::Rect bar = u.next_rect(0, 8);
			self.r.rounded_rect(bar, 4, t.well);
			self.r.rounded_rect({ bar.x, bar.y, math::max(bar.w * k, 8.0f), bar.h }, 4, t.accent);
			u.space(8);
			u.begin_row(t.widget_h);
			if (u.button(i18n::tr("cal.skip"), 0)) self.cal_next(true);
			if (u.button(i18n::tr("cal.cancel"), 0)) self.cal_cancel();
			u.end_row();
		case DONE:
			self.cal_result_line(i18n::tr("cal.audio_offset"), c.has_audio, c.audio_ms, c.audio_spread, c.audio_taps);
			self.cal_result_line(i18n::tr("cal.visual_offset"), c.has_visual, c.visual_ms, c.visual_spread, c.visual_taps);
			if ((c.has_audio && c.audio_spread / 1000 > play::CAL_SPREAD_OK) || (c.has_visual && c.visual_spread / 1000 > play::CAL_SPREAD_OK))
			{
				u.label(i18n::tr("cal.uneven"), t.bad, 15);
			}
			u.label(i18n::tr("cal.save_note"), t.text_dim, 15);
			u.space(12);
			u.begin_row(t.widget_h);
			bool measured = c.has_audio || c.has_visual;
			if (u.button(string::tformat("%s%s", i18n::tr("cal.save"), CAL_SAVE), 160, true, !measured)) self.cal_save();
			if (u.button(i18n::tr("cal.again"), 0)) self.cal_begin(AUDIO);
			if (u.button(i18n::tr("cal.cancel"), 0)) self.cal_cancel();
			u.end_row();
	}
	u.end_panel();
}

fn void App.cal_result_line(&self, String what, bool ok, double ms, double spread, int taps)
{
	Ui* u = &self.ui;
	String v = ok ? string::tformat(i18n::tr("cal.result"), what, ms, taps, spread) :
	           string::tformat(i18n::tr(taps > 0 ? "cal.too_few" : "cal.skipped"), what, taps);
	u.label(v, ok ? u.theme.text : u.theme.text_dim);
}

<*
 D72: where the play screen draws the sheet (song seconds): the playhead's position, moved ahead by how much later
 the screen shows it than the ear hears it (the visual offset less the audio offset), while the music runs on its
 own (no hand waiting).
*>
fn double App.play_view_pos(&self)
{
	PlayScreen* p = &self.play_screen;
	double pos = p.ses.pos;
	if (!p.ses.running() || p.ses.waiting()) return pos;
	pos += (double)(self.settings.visual_offset_ms - self.settings.audio_offset_ms) / 1000.0 * p.ses.tempo;
	return math::clamp(pos, 0.0, p.ses.end_sec());
}

<* --cal-bot (self-tests): starts at once and taps 25 ms after each click, 45 ms after each flash, a little unevenly. *>
fn void App.cal_bot_step(&self, double now)
{
	Calibration* c = &self.calib;
	if (c.step == INTRO)
	{
		self.cal_begin(AUDIO);
		return;
	}
	if (c.step != AUDIO && c.step != VISUAL) return;
	int k = (int)c.errs.len() + play::CAL_LEAD_BEATS;
	double late = (c.step == AUDIO ? 0.025 : 0.045) + (double)(k % 5 - 2) * 0.003;
	if (now >= c.start + k * play::CAL_BEAT + late) self.cal_tap(c.start + k * play::CAL_BEAT + late);
}

