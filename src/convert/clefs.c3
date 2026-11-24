// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Converter: automatic clef changes (D152). Per staff and measure, the treble and bass clef are scored by the
 ledger lines their notes would need beyond the first (one ledger line reads easily; further ones count
 squared, so a few far-out notes weigh more than many near ones). The
 clef sequence minimises the total plus a penalty per change and a small cost for every measure away from the
 staff's home clef (treble above, bass below), so a staff only changes for a passage that clearly needs it and
 returns home afterwards. Changes happen at measure starts.
*>
module mtrain::convert;
import mtrain::score;
import std::math;

const double CLEF_CHANGE = 8;
const double AWAY_FROM_HOME = 2;
// Diatonic positions (step + 7 * octave) of the outer staff lines.
const int TREBLE_BOTTOM = 30; // E4
const int TREBLE_TOP = 38;    // F5
const int BASS_BOTTOM = 18;   // G2
const int BASS_TOP = 26;      // A3

fn int ledgers(int d, int bottom, int top)
{
	if (d < bottom - 1) return (bottom - d) / 2;
	if (d > top + 1) return (d - top) / 2;
	return 0;
}

fn void choose_clefs(Score* s)
{
	s.clefs.clear();
	sz nm = s.measures.len();
	if (nm == 0) return;
	double[] cost = mem::new_array(double, nm * 2); // [measure * 2 + clef], clef 0 = G, 1 = F
	char[] from = mem::new_array(char, nm * 2);
	double[] total = mem::new_array(double, nm * 2);
	char[] clef = mem::new_array(char, nm);
	defer
	{
		free(cost);
		free(from);
		free(total);
		free(clef);
	}
	for (char st = 1; st <= 2; st++)
	{
		char home = st == 1 ? 0 : 1;
		cost[..] = 0;
		foreach (&n : s.notes)
		{
			if (n.staff != st) continue;
			int d = n.step + 7 * n.octave;
			int lg = math::max(ledgers(d, TREBLE_BOTTOM, TREBLE_TOP) - 1, 0);
			int lf = math::max(ledgers(d, BASS_BOTTOM, BASS_TOP) - 1, 0);
			cost[(sz)n.measure * 2] += (double)(lg * lg);
			cost[(sz)n.measure * 2 + 1] += (double)(lf * lf);
		}
		for (sz m = 0; m < nm; m++)
		{
			for (sz c = 0; c < 2; c++)
			{
				double own = cost[m * 2 + c] + (c == home ? 0 : AWAY_FROM_HOME);
				if (m == 0)
				{
					total[c] = own + (c == home ? 0 : CLEF_CHANGE); // starting away from home is a change too
					continue;
				}
				double stay = total[(m - 1) * 2 + c];
				double change = total[(m - 1) * 2 + (1 - c)] + CLEF_CHANGE;
				total[m * 2 + c] = own + math::min(stay, change);
				from[m * 2 + c] = (char)(stay <= change ? c : 1 - c);
			}
		}
		clef[nm - 1] = total[(nm - 1) * 2] <= total[(nm - 1) * 2 + 1] ? 0 : 1;
		for (sz m = nm - 1; m > 0; m--) clef[m - 1] = from[m * 2 + clef[m]];
		for (sz m = 0; m < nm; m++)
		{
			char prev = m == 0 ? home : clef[m - 1];
			if (clef[m] == prev) continue;
			ClefChange cc = clef[m] == 0 ? { .staff = st, .sign = G, .line = 2 } : { .staff = st, .sign = F, .line = 4 };
			cc.tick = m == 0 ? 0 : s.measures[m].tick;
			s.clefs.push(cc);
		}
	}
	s.sort();
}
