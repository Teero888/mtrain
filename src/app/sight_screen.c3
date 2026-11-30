// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Sight-reading (D295-D305), from the main menu: an aim trainer for reading notes. The setup (D302) picks the clef,
 the range, the sharps and flats (D301), single notes or chords (D297) and the round's length; Start begins a round
 of prompts shown one at a time on a staff, each timed from appearing to being played on its exact keys (D298), a
 wrong key one more attempt (D299). A hit's time and attempts pop up above the staff with a trail of the last ones
 below (D303); the end of the round shows its numbers, the slowest notes and the history of rounds with the same
 setup (D304). The round logic is mtrain::sight.

 Keys: in the setup the menu keys and Enter on Start; during a round only the MIDI keyboard (Esc goes back to the
 setup, the round is dropped); on the results Enter plays another round, Esc goes back to the setup.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::i18n, mtrain::score, mtrain::importer, mtrain::sight, mtrain::midi, mtrain::bind, mtrain::store, mtrain::play;
import std::io, std::math, std::time, std::time::clock, std::collections::list;

enum SightPhase : char
{
	SETUP,
	READY,   // a moment before the first prompt
	RUN,
	RESULTS,
}

const double SIGHT_READY_S = 1.2;    // "Get ready" before the first prompt
const double SIGHT_POP_S = 1.3;      // a hit's time stays up this long
const double SIGHT_WRONG_S = 0.35;   // a wrong key tints the note this long
const int SIGHT_TRAIL = 10;          // hits shown under the staff
const int SIGHT_WORST = 5;           // slowest prompts on the results
const double SIGHT_FAST_MS = 800;    // PV: green below, yellow below SIGHT_SLOW_MS, red above
const double SIGHT_SLOW_MS = 1600;

<* A prompt engraved: a bar of one whole note or chord, no time signature. *>
struct SightView
{
	Engraving e;
	bool ok;
}

fn void SightView.free(&self)
{
	if (self.ok) self.e.free();
	self.ok = false;
}

<* The prompt as a one-bar MusicXML piece (temp memory). *>
fn String prompt_xml(Prompt* p, sight::Clef clef, int fifths)
{
	DString d;
	d.tinit();
	int staves = clef == GRAND ? 2 : 1;
	d.appendf("<?xml version=\"1.0\" encoding=\"UTF-8\"?><score-partwise version=\"4.0\"><part-list><score-part id=\"P1\">"
	          "<part-name>Piano</part-name></score-part></part-list><part id=\"P1\"><measure number=\"1\"><attributes>"
	          "<divisions>1</divisions><key><fifths>%d</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time>"
	          "<staves>%d</staves>", fifths, staves);
	if (clef == BASS)
	{
		d.append("<clef><sign>F</sign><line>4</line></clef>");
	}
	else
	{
		d.append("<clef number=\"1\"><sign>G</sign><line>2</line></clef>");
		if (clef == GRAND) d.append("<clef number=\"2\"><sign>F</sign><line>4</line></clef>");
	}
	d.append("</attributes>");
	for (int i = 0; i < p.count; i++)
	{
		Pitch* n = &p.p[i];
		d.appendf("<note>%s<pitch><step>%c</step>", i ? "<chord/>" : "", sight::STEP_NAMES[n.step]);
		if (n.alter) d.appendf("<alter>%d</alter>", n.alter);
		d.appendf("<octave>%d</octave></pitch><duration>4</duration><voice>1</voice><type>whole</type><staff>%d</staff></note>",
		          n.octave, clef == GRAND ? n.staff : 1);
	}
	d.append("</measure></part></score-partwise>");
	return d.str_view();
}

fn void SightView.build(&self, Prompt* p, sight::Clef clef, int fifths)
{
	self.free();
	Score s;
	if (catch err = importer::import_musicxml(&s, prompt_xml(p, clef, fifths)))
	{
		io::eprintfn("sight-reading: could not build the prompt %s: %s", p.name(), err);
		s.free();
		return;
	}
	defer s.free();
	self.e.init();
	engrave::engrave(&self.e, &s, { .no_time = true });
	self.ok = true;
}

<* Draws it centred in r, as large as fits (up to max_sp pixels per staff space); returns where (ox, oy, sp). *>
fn float[3] App.sight_draw_view(&self, SightView* v, gfx::Rect r, float max_sp, Color ink)
{
	if (!v.ok) return {};
	Engraving* e = &v.e;
	float sp = math::min(max_sp, math::min(r.h / (e.bottom - e.top + 2), r.w / (e.width + 2)));
	float ox = r.x + (r.w - e.width * sp) / 2;
	float oy = r.y + r.h / 2 - (e.top + e.bottom) / 2 * sp;
	Color[5] inks = { ink, ink, ink, ink, ink };
	draw_engraving_inks(&self.r, &self.fonts, e, ox, oy, sp, -10, e.width + 10, inks);
	return { ox, oy, sp };
}

<*
 D306 (owner: "it should show the note on screen that you pressed in red if you miss just like in the wait/train
 mode"): the wrong keys of this prompt as red noteheads at their pitch, just right of it, fading as in the play
 screen's ghosts (D131); on the grand staff on the staff the key belongs to (middle C up on top).
*>
fn void App.sight_draw_ghosts(&self, SightView* v, float[3] at)
{
	SightScreen* ss = &self.sight;
	if (!v.ok) return;
	Engraving* e = &v.e;
	float ox = at[0];
	float oy = at[1];
	float sp = at[2];
	double now = gfx::time();
	KeySig key = { .fifths = (ichar)ss.round.fifths };
	foreach (i, &g : ss.ghosts)
	{
		float alpha = (float)math::clamp(1 - (now - g.born) / play::GHOST_SECONDS, 0.0, 1.0);
		if (alpha <= 0) continue;
		int staff = ss.round.setup.clef == GRAND && g.midi < 60 ? 2 : 1;
		bool bass = ss.round.setup.clef == BASS || staff == 2;
		ClefChange clef = { .staff = (char)staff, .sign = bass ? ClefSign.F : ClefSign.G, .line = bass ? 4 : 2 };
		Note n = { .midi = (char)g.midi };
		score::spell(&n, key);
		float y = e.staff_y[staff - 1] + engrave::clef_y(clef, n.step, n.octave);
		// Right of the prompt, later ones further right.
		float x = e.x_at(0) + 3.8f + (float)(i % 3) * 2.8f; // clear of the chord and of its own accidental
		Color col = self.ui.theme.bad.with_alpha(alpha);
		float gx = ox + x * sp;
		float gy = oy + y * sp;
		float top = e.staff_y[staff - 1];
		for (float l = top - 1; l >= y - 0.01f; l -= 1) self.r.bar(gx - 0.3f * sp, oy + l * sp, gx + 1.6f * sp, oy + l * sp, 0.16f * sp, col);
		for (float l = top + 5; l <= y + 0.01f; l += 1) self.r.bar(gx - 0.3f * sp, oy + l * sp, gx + 1.6f * sp, oy + l * sp, 0.16f * sp, col);
		self.r.glyph(&self.fonts.music, Sym.NOTEHEAD_BLACK.cp, gx, gy, 4 * sp, col);
		if (n.alter != key_alter(key, n.step))
		{
			Sym acc = n.alter > 0 ? Sym.ACCIDENTAL_SHARP : (n.alter < 0 ? Sym.ACCIDENTAL_FLAT : Sym.ACCIDENTAL_NATURAL);
			self.r.glyph(&self.fonts.music, acc.cp, gx - (acc.width() + 0.25f) * sp, gy, 4 * sp, col);
		}
	}
}

<* A wrong key of the current prompt (D306). *>
struct SightGhost
{
	int midi;
	double born; // UI time
}

struct SightScreen
{
	SightPhase phase;
	bool ready;            // loaded (stats) once
	sight::Stats stats;
	Round round;
	bool has_round;
	double ready_until;    // UI time the first prompt appears
	SightView view;        // the current prompt
	int view_of;           // the prompt number it shows (-1 = none)
	double wrong_at;       // UI time of the last wrong key
	double hit_at;         // UI time of the last hit
	List{SightGhost} ghosts; // D306: wrong keys of the current prompt
	DString lo_text;       // the range fields (note names, D302)
	DString hi_text;
	String note;           // a line under the setup (e.g. the range was narrowed to the keyboard's), owned
	RoundRecord rec;       // the finished round
	SightView[SIGHT_WORST] worst;
	double[SIGHT_WORST] worst_ms;
	int[SIGHT_WORST] worst_attempts;
	int worst_count;
}

fn bool SightScreen.running(&self) => self.phase == READY || self.phase == RUN;

fn void SightScreen.free(&self)
{
	if (!self.ready) return;
	self.stats.free();
	if (self.has_round) self.round.free();
	self.view.free();
	foreach (&w : self.worst) w.free();
	self.lo_text.free();
	self.hi_text.free();
	self.ghosts.free();
	free(self.note);
	self.ready = false;
}

<* The setup kept in settings.ini (D302). *>
fn Setup App.sight_setup(&self)
{
	Settings* st = &self.settings;
	Setup s = sight::DEFAULT_SETUP;
	foreach (c : sight::Clef::values) if (c.key[11..] == st.sight_clef) s.clef = c;
	foreach (a : sight::Accidentals::values) if (a.key[10..] == st.sight_acc) s.acc = a;
	s.lo = math::clamp(st.sight_lo, 0, 127);
	s.hi = math::clamp(st.sight_hi, s.lo, 127);
	s.chord = math::clamp(st.sight_chord, 1, sight::MAX_CHORD);
	s.span = st.sight_span;
	s.length = st.sight_length;
	return s;
}

fn void App.sight_store(&self, Setup s)
{
	Settings* st = &self.settings;
	free(st.sight_clef);
	st.sight_clef = s.clef.key[11..].copy(mem);
	free(st.sight_acc);
	st.sight_acc = s.acc.key[10..].copy(mem);
	st.sight_lo = s.lo;
	st.sight_hi = s.hi;
	st.sight_chord = s.chord;
	st.sight_span = s.span;
	st.sight_length = s.length;
}

fn void App.sight_fields(&self)
{
	SightScreen* ss = &self.sight;
	ss.lo_text.clear();
	ss.lo_text.append(shown_note(self.settings.sight_lo));
	ss.hi_text.clear();
	ss.hi_text.append(shown_note(self.settings.sight_hi));
}

fn void App.sight_open(&self)
{
	SightScreen* ss = &self.sight;
	if (!ss.ready)
	{
		ss.stats.init();
		ss.stats.load(self.profile_dir);
		ss.lo_text.init(mem);
		ss.hi_text.init(mem);
		ss.note = "".copy(mem);
		ss.view_of = -1;
		ss.ghosts.init(mem);
		ss.ready = true;
	}
	self.sight_fields();
	ss.phase = SETUP;
	self.screen = SIGHT;
	self.ui.nav_focus = self.ui.id(SIGHT_START_ID);
}

fn void App.sight_set_note(&self, String s)
{
	free(self.sight.note);
	self.sight.note = s.copy(mem);
}

<* Start: the range narrowed to the keyboard's (D302), a new round after a short "get ready". *>
fn void App.sight_start(&self)
{
	SightScreen* ss = &self.sight;
	Setup s = self.sight_setup();
	self.sight_set_note("");
	int klo, khi;
	if (self.key_range(&klo, &khi) && (s.lo < klo || s.hi > khi))
	{
		int lo = math::max(s.lo, klo);
		int hi = math::min(s.hi, khi);
		if (hi - lo < 4)
		{
			self.sight_set_note(string::tformat(i18n::tr("sight.outside_keyboard"), shown_note(klo), shown_note(khi)));
			return;
		}
		s.lo = lo;
		s.hi = hi;
		self.sight_set_note(string::tformat(i18n::tr("sight.narrowed"), shown_note(lo), shown_note(hi)));
	}
	if (sight::candidates(&s, 0).len == 0)
	{
		self.sight_set_note(i18n::tr("sight.no_notes"));
		return;
	}
	if (ss.has_round) ss.round.free();
	ss.round.start(s, &ss.stats, self.opt.sight_bot ? 0x5157 : (ulong)clock::now() ^ 0x5157); // the bot: the same round every time
	ss.has_round = true;
	ss.view_of = -1;
	ss.wrong_at = -10;
	ss.hit_at = -10;
	ss.phase = READY;
	ss.ready_until = gfx::time() + SIGHT_READY_S;
	ss.ghosts.clear();
	if (self.settings.ui_sounds && self.audio) self.audio.ui_sound(CONFIRM);
}

<* Esc: from a round or the results back to the setup (a round not finished is dropped), from the setup to the menu. *>
fn void App.sight_back(&self)
{
	SightScreen* ss = &self.sight;
	if (ss.phase == SETUP)
	{
		self.screen = MENU;
		self.ui.nav_focus = self.ui.id(i18n::tr("menu.sight"));
		return;
	}
	ss.phase = SETUP;
	self.ui.nav_focus = self.ui.id(SIGHT_START_ID);
}

<* A key of the MIDI keyboard (D298, D299). *>
fn void App.sight_midi(&self, MidiEvent* ev)
{
	SightScreen* ss = &self.sight;
	if (!ss.has_round || ev.data1 >= 128) return;
	long t = ev.time_ns > 0 ? ev.time_ns : (long)clock::now();
	if (ev.is_note_off())
	{
		ss.round.key_up(ev.data1);
		return;
	}
	if (!ev.is_note_on()) return;
	if (ss.phase != RUN)
	{
		ss.round.key_up(ev.data1); // nothing counts outside the round (and nothing stays held)
		if (ss.phase == RESULTS) return;
		ss.round.down[ev.data1] = true;
		return;
	}
	switch (ss.round.key_down(ev.data1, t))
	{
		case WRONG:
			ss.wrong_at = gfx::time();
			// D306: where it was played; the same key again just shows again.
			foreach (i, &g : ss.ghosts) if (g.midi == ev.data1) { ss.ghosts.remove_at(i); break; }
			ss.ghosts.push({ ev.data1, ss.wrong_at });
			if (self.settings.ui_sounds && self.audio) self.audio.ui_sound(COMBO_BREAK);
		case HIT:
			ss.hit_at = gfx::time();
			ss.ghosts.clear();
			if (self.settings.ui_sounds && self.audio) self.audio.ui_sound(CLICK);
			if (ss.round.done) self.sight_finish();
		case NOTHING:
			break;
	}
}

<* The round is over: kept in sight.csv (D304), the notes' times in sight_notes.csv (D300), the results shown. *>
fn void App.sight_finish(&self)
{
	SightScreen* ss = &self.sight;
	ss.rec = ss.round.record((long)time::now().to_seconds());
	if (catch err = sight::append_round(self.profile_dir, &ss.rec)) io::eprintfn("saving sight.csv failed: %s", err);
	if (catch err = ss.stats.save(self.profile_dir)) io::eprintfn("saving sight_notes.csv failed: %s", err);
	// The slowest prompts (a wrong try first counts as slower).
	foreach (&w : ss.worst) w.free();
	ss.worst_count = 0;
	List{int} order;
	order.tinit();
	foreach (i, &h : ss.round.hits) order.push((int)i);
	int[] o = order.array_view();
	for (sz a = 1; a < o.len; a++)
	{
		int x = o[a];
		sz b = a;
		while (b > 0 && hit_worse(&ss.round.hits[x], &ss.round.hits[o[b - 1]])) { o[b] = o[b - 1]; b--; }
		o[b] = x;
	}
	foreach (k : o)
	{
		if (ss.worst_count >= SIGHT_WORST) break;
		sight::Hit* h = &ss.round.hits[k];
		ss.worst[ss.worst_count].build(&h.prompt, ss.round.setup.clef, ss.round.fifths);
		ss.worst_ms[ss.worst_count] = h.ms;
		ss.worst_attempts[ss.worst_count] = h.attempts;
		ss.worst_count++;
	}
	ss.phase = RESULTS;
	self.ui.nav_focus = self.ui.id(i18n::tr("sight.again"));
}

fn bool hit_worse(sight::Hit* a, sight::Hit* b)
{
	if ((a.attempts > 1) != (b.attempts > 1)) return a.attempts > 1;
	return a.ms > b.ms;
}

fn Color App.sight_ms_color(&self, double ms, int attempts)
{
	Theme* t = &self.ui.theme;
	if (attempts > 1 || ms >= SIGHT_SLOW_MS) return t.bad;
	return ms < SIGHT_FAST_MS ? t.good : t.judge_good;
}

// ---------------------------------------------------------------------------------------------
// Drawing

fn void App.draw_sight(&self)
{
	SightScreen* ss = &self.sight;
	Ui* u = &self.ui;
	u.background();
	// D303: during a round the MIDI keyboard plays; its keys bound to menu actions don't steer the screen.
	if (ss.phase == READY || ss.phase == RUN) self.set_binding_context(bind::Context.PLAY);
	switch (ss.phase)
	{
		case SETUP: self.draw_sight_setup();
		case READY:
		case RUN: self.draw_sight_round();
		case RESULTS: self.draw_sight_results();
	}
}

const String SIGHT_START_ID = "###sight-start";

<* D321: a label in the setup's label column, its control to the right of it. *>
fn void App.sight_row_label(&self, String text, float w)
{
	Ui* u = &self.ui;
	gfx::Rect r = u.next_rect(w, u.theme.widget_h);
	u.text_in(u.font, text, r, u.theme.text_size, u.theme.text_dim, 0);
}

<*
 D321 (owner: "the left UI needs a rework since it does not look great and could have better UX. also remove the long
 feature descriptions"): a label column with each choice one connected switch (as D316), the chord width only for
 chords, and a big Start at the bottom right saying how many notes it starts.
*>
fn void App.draw_sight_setup(&self)
{
	SightScreen* ss = &self.sight;
	Ui* u = &self.ui;
	float w = self.r.view_w;
	float h = self.r.view_h;
	float row = u.theme.widget_h;
	u.text_in(&self.fonts.bold, i18n::tr("screen.sight"), { 40, 16, w - 80, 34 }, 26, u.theme.text);
	float lw = math::min(600.0f, w * 0.42f);
	gfx::Rect left = { 40, 72, lw, h - 112 };
	gfx::Rect right = { 40 + lw + 24, 72, w - lw - 104, h - 112 };
	Setup s = self.sight_setup();
	Setup before = s;
	u.begin_panel(left, i18n::tr("sight.setup"));
	u.space(8);
	String[*] row_keys = { "sight.clef", "sight.range", "sight.accidentals", "sight.notes_at_once", "sight.span", "sight.length" };
	float label_w = 0;
	foreach (k : row_keys) label_w = math::max(label_w, u.font.measure(i18n::tr(k), u.theme.text_size));
	label_w += 20;
	// Clef: picking one sets its usual range.
	u.begin_row(row);
	self.sight_row_label(i18n::tr("sight.clef"), label_w);
	String[sight::Clef::values.len] clefs;
	foreach (i, c : sight::Clef::values) clefs[i] = i18n::tr(c.key);
	int clef = s.clef.ordinal;
	if (self.switch_row("##sight-clef", &clefs, &clef))
	{
		s.clef = sight::Clef::values[clef];
		s.clef.default_range(&s.lo, &s.hi);
	}
	u.end_row();
	// The range (D302), as note names.
	u.begin_row(row);
	self.sight_row_label(i18n::tr("sight.range"), label_w);
	foreach (i, d : (DString*[2]){ &ss.lo_text, &ss.hi_text })
	{
		if (i == 1)
		{
			gfx::Rect dash = u.next_rect(16, row);
			u.text_in(&self.fonts.regular, "–", dash, 18, u.theme.text_dim, 0.5f);
		}
		Layout* l = u.layout();
		u.push_layout({ l.x, l.y, 84, row });
		if (u.text_input(i == 0 ? "##sight-lo" : "##sight-hi", d, i == 0 ? "C4" : "C6"))
		{
			// A valid name applies at once.
			if (try n = typed_note(d.str_view()))
			{
				if (i == 0) { s.lo = math::min(n, s.hi); } else { s.hi = math::max(n, s.lo); }
			}
		}
		u.pop_layout();
	}
	int klo, khi;
	if (self.key_range(&klo, &khi))
	{
		u.space(8);
		String kb = string::tformat(i18n::tr("sight.keyboard_range"), shown_note(klo), shown_note(khi));
		u.text_in(&self.fonts.regular, kb, u.next_rect(0, row), 14, u.theme.text_dim, 0);
	}
	u.end_row();
	// Sharps and flats (D301).
	u.begin_row(row);
	self.sight_row_label(i18n::tr("sight.accidentals"), label_w);
	String[sight::Accidentals::values.len] accs;
	foreach (i, a : sight::Accidentals::values) accs[i] = i18n::tr(a.key);
	int acc = s.acc.ordinal;
	if (self.switch_row("##sight-acc", &accs, &acc)) s.acc = sight::Accidentals::values[acc];
	u.end_row();
	// Notes at once (D297) and, for chords, how wide.
	u.begin_row(row);
	self.sight_row_label(i18n::tr("sight.notes_at_once"), label_w);
	String[sight::MAX_CHORD] sizes;
	for (int n = 1; n <= sight::MAX_CHORD; n++) sizes[n - 1] = string::tformat("%d", n);
	int chord = s.chord - 1;
	if (self.switch_row("##sight-chord", &sizes, &chord)) s.chord = chord + 1;
	u.end_row();
	int[*] spans = { 7, 9, 12, 16 };
	if (s.chord > 1)
	{
		u.begin_row(row);
		self.sight_row_label(i18n::tr("sight.span"), label_w);
		String[spans.len] span_labels;
		int span = -1;
		foreach (i, semis : spans)
		{
			span_labels[i] = i18n::tr(string::tformat("sight.span_%d", semis));
			if (s.span == semis) span = (int)i;
		}
		if (self.switch_row("##sight-span", &span_labels, &span)) s.span = spans[span];
		u.end_row();
	}
	int[*] lengths = { 10, 20, 30, 50 };
	u.begin_row(row);
	self.sight_row_label(i18n::tr("sight.length"), label_w);
	String[lengths.len] length_labels;
	int length = -1;
	foreach (i, n : lengths)
	{
		length_labels[i] = string::tformat("%d", n);
		if (s.length == n) length = (int)i;
	}
	if (self.switch_row("##sight-len", &length_labels, &length)) s.length = lengths[length];
	u.end_row();
	if (ss.note.len)
	{
		u.space(4);
		u.paragraph(ss.note, u.theme.text_dim, 15);
	}
	// Start, at the bottom right, saying what it starts.
	float start_h = math::round(row * 1.15f);
	Layout* l = u.layout();
	String label = string::tformat(i18n::tr("sight.start_n"), s.length);
	float bw = math::max(220.0f, self.fonts.semibold.measure(label, u.theme.text_size) + 80);
	u.push_layout({ l.area.right() - bw, l.area.bottom() - start_h - u.theme.spacing, bw, start_h }); // (the button's spacing ends at the bottom)
	Theme t = u.theme;
	u.theme.widget_h = start_h;
	if (u.button(string::tformat("▶  %s%s", label, SIGHT_START_ID), bw, true)) self.sight_start();
	u.theme = t;
	u.pop_layout();
	u.end_panel();
	self.sight_store(s);
	if (s.clef != before.clef) self.sight_fields(); // (typing in a field leaves it as typed)
	// D304: how rounds with this setup went.
	u.begin_panel(right, i18n::tr("sight.progress"));
	self.draw_sight_history(right, &s);
	u.end_panel();
}

fn double RoundRecord.first_pct(&self) => self.notes ? 100.0 * self.first_try / self.notes : 0.0;

<* D321: past rounds with this setup: tiles (rounds, best and last speed, last accuracy) over the chart. *>
fn void App.draw_sight_history(&self, gfx::Rect panel, Setup* s)
{
	Ui* u = &self.ui;
	List{RoundRecord} same;
	same.tinit();
	foreach (&r : sight::load_rounds_temp(self.profile_dir)) if (r.setup.same(s)) same.push(*r);
	if (same.len() == 0)
	{
		u.label(i18n::tr("sight.no_rounds"), u.theme.text_dim, 15);
		return;
	}
	double best = same[0].avg_ms;
	foreach (&r : same) best = math::min(best, r.avg_ms);
	RoundRecord* last = &same[^1];
	String[4] values = {
		string::tformat("%d", same.len()), string::tformat("%.0f ms", best), string::tformat("%.0f ms", last.avg_ms),
		string::tformat("%.0f %%", last.first_pct()),
	};
	String[4] labels = { i18n::tr("sight.stat_rounds"), i18n::tr("sight.stat_best"), i18n::tr("sight.stat_last"), i18n::tr("sight.stat_last_acc") };
	Color[4] inks = { u.theme.text, u.theme.accent, u.theme.accent, u.theme.accent2 };
	float th = 50;
	gfx::Rect tiles = u.next_rect(0, th);
	float gap = u.theme.spacing;
	float tw = (tiles.w - gap * 3) / 4;
	for (int i = 0; i < 4; i++)
	{
		gfx::Rect t = { tiles.x + (tw + gap) * i, tiles.y, tw, th };
		self.r.rounded_rect(t, 14, u.theme.panel_hover.with_alpha(0.7f));
		u.text_in(&self.fonts.bold, values[i], { t.x + 14, t.y + 3, t.w - 28, 26 }, 20, inks[i]);
		u.text_in(u.font, labels[i], { t.x + 14, t.y + 28, t.w - 28, 18 }, 13, u.theme.text_dim);
	}
	Layout* l = u.layout();
	gfx::Rect g = { l.x + 56, l.y + 36, l.area.w - 112, math::max(80.0f, panel.bottom() - l.y - 96) };
	self.draw_sight_chart(g, same.array_view());
}

<*
 D321 (owner: "the right graph also needs to plot the accuracy and not just the speed"; picked one chart, two axes):
 each round's average ms (left axis, accent) and first-try % (right axis, 0-100 %, accent2), oldest left. The axes
 share five steps; hovering a round shows both and when.
*>
fn void App.draw_sight_chart(&self, gfx::Rect g, RoundRecord[] rounds)
{
	Ui* u = &self.ui;
	Theme* t = &u.theme;
	if (rounds.len > 60) rounds = rounds[^60..];
	const int STEPS = 5;
	double slowest = 1000;
	foreach (&r : rounds) slowest = math::max(slowest, r.avg_ms);
	double top = math::ceil(slowest / STEPS / 100) * 100 * STEPS; // steps of whole hundreds
	for (int k = 0; k <= STEPS; k++)
	{
		float y = g.bottom() - (float)k / STEPS * g.h;
		self.r.rect({ g.x, y, g.w, 1 }, t.border.fade(k == 0 ? 3.0f : 1.0f));
		u.text_in(&self.fonts.regular, string::tformat("%.0f", top * k / STEPS), { g.x - 56, y - 8, 48, 16 }, 13, t.text_dim, 1);
		u.text_in(&self.fonts.regular, string::tformat("%d %%", 100 * k / STEPS), { g.right() + 8, y - 8, 48, 16 }, 13, t.text_dim, 0);
	}
	// The axes' names in their lines' colours, and a legend under the chart.
	u.text_in(&self.fonts.semibold, "ms", { g.x - 56, g.y - 30, 48, 16 }, 13, t.accent, 1);
	u.text_in(&self.fonts.semibold, "%", { g.right() + 8, g.y - 30, 48, 16 }, 13, t.accent2, 0);
	float lx = g.x;
	foreach (i, key : (String[2]){ "sight.legend_speed", "sight.legend_accuracy" })
	{
		Color c = i == 0 ? t.accent : t.accent2;
		String text = i18n::tr(key);
		self.r.circle(lx + 5, g.bottom() + 26, 5, c);
		u.text_in(&self.fonts.regular, text, { lx + 16, g.bottom() + 17, 400, 18 }, 14, t.text_dim, 0);
		lx += 16 + self.fonts.regular.measure(text, 14) + 28;
	}
	sz n = rounds.len;
	float dx = n > 1 ? g.w / (float)(n - 1) : 0;
	float[2] px, py;
	int hovered = -1;
	foreach (i, &r : rounds)
	{
		float x = n > 1 ? g.x + dx * i : g.x + g.w / 2;
		float[2] y = { g.bottom() - (float)(r.avg_ms / top) * g.h, g.bottom() - (float)(r.first_pct() / 100) * g.h };
		for (int k = 0; k < 2; k++)
		{
			if (i > 0) self.r.line(px[k], py[k], x, y[k], 2.5f, k == 0 ? t.accent : t.accent2);
			px[k] = x;
			py[k] = y[k];
		}
		float half = n > 1 ? dx / 2 : g.w / 2;
		if (u.mouse_over({ x - half, g.y, half * 2, g.h })) hovered = (int)i;
	}
	foreach (i, &r : rounds)
	{
		float x = n > 1 ? g.x + dx * i : g.x + g.w / 2;
		float[2] y = { g.bottom() - (float)(r.avg_ms / top) * g.h, g.bottom() - (float)(r.first_pct() / 100) * g.h };
		bool big = i + 1 == n || i == hovered;
		if (i == hovered) self.r.rect({ x - 0.5f, g.y, 1, g.h }, t.border.fade(2.0f));
		for (int k = 0; k < 2; k++)
		{
			Color c = k == 0 ? t.accent : t.accent2;
			self.r.circle(x, y[k], big ? 6 : 4, c);
			if (big) self.r.circle(x, y[k], 2.5f, t.text);
		}
	}
	if (hovered >= 0)
	{
		RoundRecord* r = &rounds[hovered];
		float x = n > 1 ? g.x + dx * hovered : g.x + g.w / 2;
		float y = math::min(g.bottom() - (float)(r.avg_ms / top) * g.h, g.bottom() - (float)(r.first_pct() / 100) * g.h);
		String tip = string::tformat(i18n::tr("sight.chart_tip"), r.avg_ms, r.first_pct(), ago_text(r.time));
		float tw = self.fonts.regular.measure(tip, 14) + 20;
		gfx::Rect box = { math::clamp(x - tw / 2, g.x, g.right() - tw), math::max(g.y - 30, y - 40), tw, 26 };
		self.r.rounded_rect(box, 6, t.panel_hover);
		u.text_in(&self.fonts.regular, tip, box, 14, t.text, 0.5f);
	}
}

fn void App.draw_sight_round(&self)
{
	SightScreen* ss = &self.sight;
	Ui* u = &self.ui;
	Theme* t = &u.theme;
	Round* rd = &ss.round;
	float w = self.r.view_w;
	float h = self.r.view_h;
	double now = gfx::time();
	int done = (int)rd.hits.len();
	// The top line: progress, average so far, first tries.
	u.text_in(&self.fonts.bold, i18n::tr("screen.sight"), { 40, 16, 400, 34 }, 26, t.text);
	double sum = 0;
	int first = 0;
	foreach (&hh : rd.hits)
	{
		sum += hh.ms;
		if (hh.attempts == 1) first++;
	}
	String top = string::tformat(i18n::tr("sight.top_line"), done, rd.setup.length, done ? sum / done : 0.0, first);
	u.text_in(&self.fonts.semibold, top, { 40, 16, w - 80, 34 }, 20, t.text_dim, 1);
	// The pop-up's band under the top line, the staff below it (high ledger lines stay clear of the pop-up).
	float pop_y = 64;
	gfx::Rect staff = { 80, pop_y + 96, w - 160, math::max(120.0f, h - 150 - (pop_y + 96) - 40) };
	if (ss.phase == READY)
	{
		u.text_in(&self.fonts.bold, i18n::tr("sight.get_ready"), staff, 40, t.text_dim, 0.5f);
		if (now < ss.ready_until) return;
		ss.phase = RUN;
	}
	// The prompt: engraved when it changes, its clock started the frame it is first drawn.
	if (ss.view_of != done)
	{
		ss.view.build(&rd.cur, rd.setup.clef, rd.fifths);
		ss.view_of = done;
	}
	if (self.opt.sight_bot) self.sight_bot_step();
	if (ss.phase != RUN) return; // (the bot finished the round)
	float wrong = (float)math::clamp(1 - (now - ss.wrong_at) / SIGHT_WRONG_S, 0.0, 1.0);
	Color ink = t.text.mix(t.bad, wrong * 0.5f);
	float[3] at = self.sight_draw_view(&ss.view, staff, 26, ink);
	self.sight_draw_ghosts(&ss.view, at);
	rd.shown((long)clock::now(), self.settings.visual_offset_ms);
	if (rd.attempts > 1)
	{
		u.text_in(&self.fonts.semibold, string::tformat(i18n::tr("sight.attempt"), rd.attempts), { staff.x, staff.bottom(), staff.w, 30 },
		          18, t.bad.mix(t.text_dim, 0.3f), 0.5f);
	}
	// D303: the last hit's time and attempts, big above the staff, rising and fading.
	float pop = (float)((now - ss.hit_at) / SIGHT_POP_S);
	if (done > 0 && pop < 1)
	{
		sight::Hit* last = &rd.hits[^1];
		Color c = self.sight_ms_color(last.ms, last.attempts).with_alpha(1 - pop * pop);
		float y = pop_y + 20 - pop * 20;
		u.text_in(&self.fonts.bold, string::tformat("%.0f ms", last.ms), { 0, y, w, 50 }, 44, c, 0.5f);
		String tries = last.attempts == 1 ? i18n::tr("sight.first_try") : string::tformat(i18n::tr("sight.tries"), last.attempts);
		u.text_in(&self.fonts.semibold, tries, { 0, y + 48, w, 24 }, 17, c, 0.5f);
	}
	// The trail: the last hits, newest on the right.
	int shown = math::min(done, SIGHT_TRAIL);
	float bw = 104;
	float gap = 8;
	float x = (w - shown * (bw + gap) + gap) / 2;
	float y = h - 120;
	for (int i = done - shown; i < done; i++)
	{
		sight::Hit* hh = &rd.hits[i];
		Color c = self.sight_ms_color(hh.ms, hh.attempts);
		gfx::Rect box = { x, y, bw, 58 };
		self.r.rounded_rect(box, 8, t.panel.mix(c, 0.18f));
		self.r.rect({ box.x, box.bottom() - 4, box.w, 4 }, c);
		u.text_in(&self.fonts.semibold, prompt_label(&hh.prompt), { box.x, box.y + 4, box.w, 20 }, 14, t.text_dim, 0.5f);
		String v = hh.attempts == 1 ? string::tformat("%.0f", hh.ms) : string::tformat("%.0f ×%d", hh.ms, hh.attempts);
		u.text_in(&self.fonts.bold, v, { box.x, box.y + 24, box.w, 24 }, 18, t.text, 0.5f);
		x += bw + gap;
	}
}

<* A prompt's notes as the interface names them ("F♯4", "C4 E4 G4"; temp memory). *>
fn String prompt_label(Prompt* p)
{
	DString d;
	d.tinit();
	for (int i = 0; i < p.count; i++)
	{
		if (i) d.append(" ");
		Pitch* n = &p.p[i];
		d.append(i18n::midi_note(n.midi, n.name()));
	}
	return d.str_view();
}

fn void App.draw_sight_results(&self)
{
	SightScreen* ss = &self.sight;
	Ui* u = &self.ui;
	Theme* t = &u.theme;
	RoundRecord* r = &ss.rec;
	float w = self.r.view_w;
	float h = self.r.view_h;
	u.text_in(&self.fonts.bold, i18n::tr("sight.results"), { 40, 16, w - 80, 34 }, 26, t.text);
	// The numbers, big.
	String[4] labels = { i18n::tr("sight.avg"), i18n::tr("sight.median"), i18n::tr("sight.first_tries"), i18n::tr("sight.total") };
	String[4] values = {
		string::tformat("%.0f ms", r.avg_ms), string::tformat("%.0f ms", r.median_ms),
		string::tformat("%.0f %%", r.notes ? 100.0 * r.first_try / r.notes : 0.0), string::tformat("%.1f s", r.total_s),
	};
	float cw = (w - 80) / 4;
	for (int i = 0; i < 4; i++)
	{
		gfx::Rect c = { 40 + cw * i, 64, cw - 16, 92 };
		self.r.rounded_rect(c, 12, t.panel);
		u.text_in(&self.fonts.regular, labels[i], { c.x, c.y + 10, c.w, 20 }, 15, t.text_dim, 0.5f);
		u.text_in(&self.fonts.bold, values[i], { c.x, c.y + 34, c.w, 44 }, 34, i == 0 ? self.sight_ms_color(r.avg_ms, 1) : t.text, 0.5f);
	}
	// The slowest prompts, each engraved with its time.
	u.text_in(&self.fonts.bold, i18n::tr("sight.slowest"), { 40, 176, w - 80, 24 }, 18, t.text, 0);
	float bw = math::min(200.0f, (w - 80) / SIGHT_WORST - 12);
	for (int i = 0; i < ss.worst_count; i++)
	{
		gfx::Rect box = { 40 + i * (bw + 12), 206, bw, 150 };
		self.r.rounded_rect(box, 10, t.panel);
		self.sight_draw_view(&ss.worst[i], { box.x + 6, box.y + 4, box.w - 12, 110 }, 9, t.text);
		Color c = self.sight_ms_color(ss.worst_ms[i], ss.worst_attempts[i]);
		String v = ss.worst_attempts[i] == 1 ? string::tformat("%.0f ms", ss.worst_ms[i])
		                                     : string::tformat("%.0f ms  ×%d", ss.worst_ms[i], ss.worst_attempts[i]);
		u.text_in(&self.fonts.bold, v, { box.x, box.bottom() - 34, box.w, 26 }, 17, c, 0.5f);
	}
	// History with this setup.
	float gy = 376;
	u.text_in(&self.fonts.bold, i18n::tr("sight.progress"), { 40, gy, w - 80, 24 }, 18, t.text, 0);
	List{RoundRecord} same;
	same.tinit();
	foreach (&x : sight::load_rounds_temp(self.profile_dir)) if (x.setup.same(&r.setup)) same.push(*x);
	self.draw_sight_chart({ 100, gy + 60, w - 200, math::max(60.0f, h - gy - 190) }, same.array_view());
	u.push_layout({ 40, h - 80, w - 80, u.theme.widget_h });
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("sight.again"), 200, true)) self.sight_start();
	if (u.button(i18n::tr("sight.to_setup"), 0)) self.sight_back();
	u.end_row();
	u.pop_layout();
}

<* --sight-bot (self-tests): plays each prompt after a while; every fourth one a wrong key first. *>
fn void App.sight_bot_step(&self)
{
	SightScreen* ss = &self.sight;
	Round* rd = &ss.round;
	if (ss.phase != RUN || rd.shown_ns == 0) return;
	long now = (long)clock::now();
	int n = (int)rd.hits.len();
	if ((double)(now - rd.shown_ns) / 1e6 < (double)(150 + (n * 397) % 700)) return;
	if (rd.attempts > 1 && gfx::time() - ss.wrong_at < 0.6) return; // the wrong key's ghost stays a moment
	MidiEvent ev = { .kind = NOTE_ON, .data2 = 80, .time_ns = now };
	if (n % 4 == 1 && rd.attempts == 1)
	{
		ev.data1 = (char)(rd.cur.p[0].midi == 127 ? 126 : rd.cur.p[0].midi + 1);
		if (!rd.cur.has(ev.data1))
		{
			self.sight_midi(&ev);
			ev.kind = NOTE_OFF;
			self.sight_midi(&ev);
			return;
		}
	}
	Prompt p = rd.cur;
	for (int i = 0; i < p.count; i++)
	{
		ev.kind = NOTE_ON;
		ev.data1 = p.p[i].midi;
		self.sight_midi(&ev);
	}
	for (int i = 0; i < p.count; i++)
	{
		ev.kind = NOTE_OFF;
		ev.data1 = p.p[i].midi;
		self.sight_midi(&ev);
	}
}
