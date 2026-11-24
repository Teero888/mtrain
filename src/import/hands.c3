// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Hand assignment for MIDI files (D23 "auto + editable"):
   1. Two or more tracks with notes (piano-midi.de style): track names ("right", "left", "RH", "LH",
      "treble", "bass") decide; otherwise the track with the higher average pitch is the right hand.
   2. A single track whose notes use two channels: the same rule per channel.
   3. Otherwise a split that follows the hands: every onset group (notes starting together) is divided
      at the point that best fits each hand's recent position, keeping each hand's span playable.
 Manual corrections (painting blocks, D83) come later and are stored per piece.
*>
module mtrain::importer;
import mtrain::score;
import std::collections::list, std::math, std::sort;

fn int hand_from_name(String name)
{
	String n = name.to_lower_tcopy();
	if (n.contains("right") || n.contains("rechts") || n.contains("rechte") || n.contains("droite") || n.contains("destra")
		|| n.contains("treble") || has_word(n, "rh") || n.contains("r.h")) return 0;
	if (n.contains("left") || n.contains("links") || n.contains("linke") || n.contains("gauche") || n.contains("sinistra")
		|| n.contains("bass") || has_word(n, "lh") || n.contains("l.h")) return 1;
	return -1;
}

<* w appears in s as a word of its own ("Piano RH", "rh-1"). *>
fn bool has_word(String s, String w)
{
	for (sz i = 0; i + w.len <= s.len; i++)
	{
		if (s[i:w.len] != w) continue;
		bool start = i == 0 || !s[i - 1].is_alpha();
		bool end = i + w.len == s.len || !s[i + w.len].is_alpha();
		if (start && end) return true;
	}
	return false;
}

fn void set_hand(Note* n, Hand h) @private
{
	n.hand = h;
	n.staff = h == RIGHT ? 1 : 2;
}

fn void assign_hands(Score* score, RawNote[] raw, TrackInfo[] tracks)
{
	// Map (track, channel) groups.
	int note_tracks = 0;
	foreach (&t : tracks) if (t.note_count > 0) note_tracks++;
	if (note_tracks >= 2)
	{
		Hand[] track_hand = mem::talloc_array(Hand, tracks.len);
		// Names first (every track named for a hand: files that double the hands on more tracks).
		int named = 0;
		foreach (i, &t : tracks)
		{
			int h = t.note_count ? hand_from_name(t.name) : -1;
			if (h >= 0)
			{
				track_hand[i] = h == 0 ? Hand.RIGHT : Hand.LEFT;
				named++;
			}
		}
		if (named == 0)
		{
			// Otherwise: highest average pitch = right hand, everything else left.
			int right = -1;
			double best = -1;
			foreach (i, &t : tracks)
			{
				if (t.note_count == 0) continue;
				double avg = (double)t.pitch_sum / t.note_count;
				if (avg > best) { best = avg; right = (int)i; }
			}
			foreach (i, &t : tracks) track_hand[i] = (int)i == right ? Hand.RIGHT : Hand.LEFT;
		}
		else
		{
			// Unnamed tracks next to named ones: by average pitch against the middle of all notes.
			long sum = 0;
			long count = 0;
			foreach (&t : tracks)
			{
				sum += t.pitch_sum;
				count += t.note_count;
			}
			double mid = count ? (double)sum / count : 60;
			foreach (i, &t : tracks)
			{
				if (t.note_count == 0 || hand_from_name(t.name) >= 0) continue;
				track_hand[i] = (double)t.pitch_sum / t.note_count >= mid ? Hand.RIGHT : Hand.LEFT;
			}
		}
		// Notes were pushed in the same order as raw; match by tick/pitch through a lookup on raw.
		assign_by(score, raw, track_hand, true);
		return;
	}
	// One track: two channels?
	long[16] count;
	long[16] sum;
	foreach (&n : raw)
	{
		count[n.channel]++;
		sum[n.channel] += n.note;
	}
	int used = 0;
	foreach (c : count) if (c > 0) used++;
	if (used == 2)
	{
		Hand[] ch_hand = mem::talloc_array(Hand, 16);
		double best = -1;
		int right = 0;
		for (int c = 0; c < 16; c++)
		{
			if (count[c] == 0) continue;
			double avg = (double)sum[c] / count[c];
			if (avg > best) { best = avg; right = c; }
		}
		for (int c = 0; c < 16; c++) ch_hand[c] = c == right ? Hand.RIGHT : Hand.LEFT;
		assign_by(score, raw, ch_hand, false);
		return;
	}
	split_by_position(score);
}

<* Assigns hands using raw note origin (track or channel). Notes and raw match by (tick, pitch, duration). *>
fn void assign_by(Score* score, RawNote[] raw, Hand[] table, bool by_track) @private
{
	// Build a sorted copy of raw with the same ordering as score.notes (tick, then pitch).
	RawNote[] sorted = mem::talloc_array(RawNote, raw.len);
	sorted[..] = raw[..];
	sort::quicksort(sorted, fn int(RawNote* a, RawNote* b) {
		if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
		return (int)a.note - (int)b.note;
	});
	foreach (i, &n : score.notes)
	{
		RawNote* rn = &sorted[i];
		set_hand(n, table[by_track ? rn.track : rn.channel]);
	}
}

const int MAX_SPAN = 14; // semitones one hand comfortably covers in a single chord

<* Position-following split (case 3). *>
fn void split_by_position(Score* score)
{
	double right_center = 72; // C5
	double left_center = 48;  // C3
	sz i = 0;
	sz n = score.notes.len();
	while (i < n)
	{
		// Onset group: notes starting within a 32nd note of the first.
		sz j = i + 1;
		long window = math::max(score.ppq / 8, 1);
		while (j < n && score.notes[j].tick - score.notes[i].tick <= window) j++;
		// Notes in the group are sorted by pitch except grace ordering; collect pitches.
		sz count = j - i;
		int best_split = 0; // notes [i, i+split) -> left, rest -> right
		double best_cost = double::max;
		for (sz s = 0; s <= count; s++)
		{
			double cost = 0;
			int lo_l = 127;
			int hi_l = 0;
			int lo_r = 127;
			int hi_r = 0;
			for (sz k = 0; k < count; k++)
			{
				int p = score.notes[i + k].midi;
				if (k < s)
				{
					cost += math::abs(p - left_center);
					lo_l = math::min(lo_l, p);
					hi_l = math::max(hi_l, p);
				}
				else
				{
					cost += math::abs(p - right_center);
					lo_r = math::min(lo_r, p);
					hi_r = math::max(hi_r, p);
				}
			}
			if (hi_l - lo_l > MAX_SPAN) cost += 100.0 * (double)(hi_l - lo_l - MAX_SPAN);
			if (hi_r - lo_r > MAX_SPAN) cost += 100.0 * (double)(hi_r - lo_r - MAX_SPAN);
			// Hands should not cross: the left hand's top note stays below the right hand's lowest.
			if (s > 0 && s < count && hi_l > lo_r) cost += 1000;
			if (cost < best_cost)
			{
				best_cost = cost;
				best_split = (int)s;
			}
		}
		// Notes are sorted by pitch within equal ticks, so "first s" = lowest s.
		for (sz k = 0; k < count; k++)
		{
			Note* note = &score.notes[i + k];
			bool left = (int)k < best_split;
			set_hand(note, left ? Hand.LEFT : Hand.RIGHT);
			if (left) { left_center = left_center * 0.8 + note.midi * 0.2; } else { right_center = right_center * 0.8 + note.midi * 0.2; }
		}
		// Keep the centres apart so one hand cannot swallow the whole keyboard.
		if (right_center - left_center < 12)
		{
			double mid = (right_center + left_center) / 2;
			right_center = mid + 6;
			left_center = mid - 6;
		}
		i = j;
	}
}
