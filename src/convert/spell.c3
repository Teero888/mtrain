// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Converter: key detection and spelling (D135). Pitches are spelled on the line of fifths (C = 0, G = 1,
 F = -1, F# = 6, Bb = -2, ...): each note takes the spelling closest to a centre of gravity that mixes the key
 (the middle of its scale; minor keys lean one step sharp for the raised 7th) with the notes just before it.
 A second pass looks at where a note goes: a chromatic step leads to the next note with a different letter
 (C C# D up, D Db C down), while sharing the letter with the note before is normal (A Ab G).
*>
module mtrain::convert;
import mtrain::score;
import std::math;

// Krumhansl–Kessler key profiles, from the tonic upwards.
const double[12] MAJOR_PROFILE = { 6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88 };
const double[12] MINOR_PROFILE = { 6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17 };
const double KEY_WEIGHT = 2;       // the key counts like this many recent notes
const double MEMORY_QUARTERS = 2;  // recent notes fade with this time constant
const double DOUBLE_ACCIDENTAL = 8;   // a double sharp/flat only where nothing else comes close (G, not F##)
const double MELODIC = 6;          // a semitone step to the next note with the same letter
const int[7] STEP_LOF = { 0, 2, 4, -1, 1, 3, 5 }; // C D E F G A B on the line of fifths

<* Key from the notes when the file has no key signature (duration-weighted Krumhansl–Schmuckler). *>
fn void detect_key(Score* s, Src[] src)
{
	double[12] h;
	foreach (&x : src) h[x.midi % 12] += (double)x.dur;
	double best = -2;
	int best_tonic = 0;
	bool best_minor = false;
	for (int mode = 0; mode < 2; mode++)
	{
		for (int t = 0; t < 12; t++)
		{
			double r = correlation(&h, t, mode == 1 ? &MINOR_PROFILE : &MAJOR_PROFILE);
			if (r > best)
			{
				best = r;
				best_tonic = t;
				best_minor = mode == 1;
			}
		}
	}
	int major_pc = best_minor ? (best_tonic + 3) % 12 : best_tonic;
	int q = major_pc * 7 % 12;
	KeySig key = { (ichar)(q <= 6 ? q : q - 12), best_minor };
	foreach (&m : s.measures) m.key = key;
}

fn double correlation(double[12]* h, int tonic, double[12]* profile)
{
	double mh = 0;
	double mp = 0;
	for (int i = 0; i < 12; i++)
	{
		mh += (*h)[(tonic + i) % 12];
		mp += (*profile)[i];
	}
	mh /= 12;
	mp /= 12;
	double cov = 0;
	double vh = 0;
	double vp = 0;
	for (int i = 0; i < 12; i++)
	{
		double a = (*h)[(tonic + i) % 12] - mh;
		double b = (*profile)[i] - mp;
		cov += a * b;
		vh += a * a;
		vp += b * b;
	}
	return vh > 0 && vp > 0 ? cov / math::sqrt(vh * vp) : 0;
}

<* Step (0..6 = C..B) and alteration of a line-of-fifths position. *>
fn void lof_pitch(int lof, char* step, ichar* alter)
{
	const char[7] LETTER = { 3, 0, 4, 1, 5, 2, 6 }; // F C G D A E B
	int k = lof + 1;
	int idx = (k % 7 + 7) % 7;
	*step = LETTER[idx];
	*alter = (ichar)((k - idx) / 7);
}

fn void Src.set_spelling(&self, int lof)
{
	lof_pitch(lof, &self.step, &self.alter);
	self.octave = (char)(((int)self.midi - self.alter) / 12 - 1);
}

fn int Src.lof(&self) => STEP_LOF[self.step] + 7 * self.alter;

<* Spelling with the lowest cost; letter_next: letter of the next note when it is a semitone away (-1 = none). *>
fn int choose_lof(int midi, double cog, int letter_next)
{
	int q = midi % 12 * 7 % 12;
	int best = q;
	double best_cost = 1e18;
	for (int c = q - 12; c <= q + 12; c += 12)
	{
		if (c < -14 || c > 19) continue;
		char step;
		ichar alter;
		lof_pitch(c, &step, &alter);
		double cost = math::abs((double)c - cog);
		if (alter >= 2 || alter <= -2) cost += DOUBLE_ACCIDENTAL;
		if (step == letter_next) cost += MELODIC;
		if (cost < best_cost)
		{
			best_cost = cost;
			best = c;
		}
	}
	return best;
}

fn void spell_all(Conv* c)
{
	Score* s = c.s;
	Src* src = c.src.array_view().ptr;
	// Pass 1: both staves together in onset order, chords spelled against the same centre.
	int n = (int)c.src.len();
	int[] ix = mem::new_array(int, n);
	defer free(ix);
	for (int i = 0; i < n; i++) ix[i] = i;
	for (int a = 1; a < n; a++)
	{
		int v = ix[a];
		int b = a;
		while (b > 0 && src[ix[b - 1]].on > src[v].on)
		{
			ix[b] = ix[b - 1];
			b--;
		}
		ix[b] = v;
	}
	double sum = 0;
	double weight = 0;
	long last = 0;
	double tau = MEMORY_QUARTERS * s.ppq;
	int g0 = 0;
	while (g0 < n)
	{
		int g1 = g0;
		long on = src[ix[g0]].on;
		while (g1 < n && src[ix[g1]].on == on) g1++;
		double fade = math::exp(-(double)(on - last) / tau);
		sum *= fade;
		weight *= fade;
		last = on;
		KeySig k = s.measures[math::max(s.measure_at(on), 0)].key;
		double centre = (double)k.fifths + 2 + (k.minor ? 1 : 0);
		double cog = (KEY_WEIGHT * centre + sum) / (KEY_WEIGHT + weight);
		for (int q = g0; q < g1; q++)
		{
			Src* x = &src[ix[q]];
			x.cog = (float)cog;
			x.set_spelling(choose_lof(x.midi, cog, -1));
		}
		for (int q = g0; q < g1; q++)
		{
			sum += src[ix[q]].lof();
			weight += 1;
		}
		g0 = g1;
	}
	// Pass 2: on each staff, a note a semitone away at the next onset.
	for (char st = 1; st <= 2; st++)
	{
		int[] sx = c.sorted(st, 0);
		defer free(sx);
		sz m = sx.len;
		sz a0 = 0;
		while (a0 < m)
		{
			sz a1 = a0;
			while (a1 < m && src[sx[a1]].on == src[sx[a0]].on) a1++;
			sz n1 = a1;
			while (n1 < m && src[sx[n1]].on == src[sx[a1]].on) n1++;
			for (sz q = a0; q < a1; q++)
			{
				Src* x = &src[sx[q]];
				int next = chromatic_neighbour(src, sx, a1, n1, x.midi);
				if (next >= 0) x.set_spelling(choose_lof(x.midi, x.cog, next));
			}
			a0 = a1;
		}
	}
}

<* Letter of the note a semitone away among sx[from..to), or -1. *>
fn int chromatic_neighbour(Src* src, int[] sx, sz from, sz to, char midi)
{
	for (sz q = from; q < to; q++)
	{
		Src* y = &src[sx[q]];
		if (math::abs((int)y.midi - (int)midi) == 1) return y.step;
	}
	return -1;
}
