// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Calibration (D19, D72, milestone 3 step 4): taps along to a steady beat, each measured against the nearest beat
 on the audio clock. The offset is the median of those errors (a stray tap doesn't move it); the spread (the median
 distance from it) says how even the taps were.
*>
module mtrain::play;
import std::math, std::sort;

const double CAL_BEAT = 0.6;       // 100 bpm
const int CAL_LEAD_BEATS = 4;      // beats before taps count
const int CAL_BEATS = 50;          // counted beats (30 s)
const int CAL_MIN_TAPS = 12;       // fewer taps than this give no result
const double CAL_SPREAD_OK = 0.040; // an even tapper stays well inside this

<* A tap at audio-clock time t against beats every `beat` seconds from `start`: its error to the nearest beat (+ = late). *>
fn double beat_error(double t, double start, double beat)
{
	double k = math::round((t - start) / beat);
	return t - (start + k * beat);
}

<* The median of errs and the median distance from it; false with fewer than CAL_MIN_TAPS taps. *>
fn bool calibration_result(double[] errs, double* median, double* spread)
{
	if (errs.len < CAL_MIN_TAPS) return false;
	double[] v = mem::new_array(double, errs.len);
	defer free(v);
	v[..] = errs[..];
	sort::quicksort(v);
	*median = mid(v);
	foreach (&x : v) *x = math::abs(*x - *median);
	sort::quicksort(v);
	*spread = mid(v);
	return true;
}

fn double mid(double[] sorted) @private
{
	sz n = sorted.len;
	return n % 2 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2;
}
