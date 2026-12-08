// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::audio_test;
import mtrain::audio, mtrain::play, mtrain::midi;
import std::math, std::io, std::thread, std::time::clock, std::io::file;

const uint SR = 48000;

<* Renders `frames` frames in device-sized blocks and returns the left channel. *>
fn float[] render_left(Audio* a, uint frames, uint block = 256)
{
	float[] left = mem::new_array(float, (sz)frames);
	float[512] buf;
	uint done = 0;
	while (done < frames)
	{
		uint n = math::min(block, frames - done);
		a.render(&buf, n);
		for (uint i = 0; i < n; i++) left[done + i] = buf[i * 2];
		done += n;
	}
	return left;
}

fn float peak(float[] s)
{
	float p = 0;
	foreach (v : s) p = math::max(p, math::abs(v));
	return p;
}

fn void metronome_clicks_land_on_exact_frames() @test
{
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	a.metronome_start(120, 4); // a click every 0.5 s = 24000 frames, starting at frame 0
	float[] l = render_left(a, SR * 2);
	defer free(l);
	// Find click onsets: first sample above a tiny threshold after >= 10 ms of silence.
	long[8] onsets;
	int count = 0;
	long silent_since = -100000;
	foreach (i, v : l)
	{
		if (math::abs(v) > 1e-4)
		{
			if ((long)i - silent_since > 480 && count < onsets.len) onsets[count++] = (long)i;
			silent_since = (long)i;
		}
	}
	assert(count == 4, "found %d clicks", count);
	for (int k = 0; k < 4; k++)
	{
		long expected = k * 24000L;
		assert(onsets[k] >= expected && onsets[k] <= expected + 2, "click %d at %d, expected %d", k, onsets[k], expected);
	}
	// The downbeat is accented (louder) than beat 2.
	float p0 = peak(l[0:2000]);
	float p1 = peak(l[24000:2000]);
	assert(p0 > p1 * 1.2f, "accent %f vs %f", p0, p1);
	a.metronome_stop();
	float[] after = render_left(a, SR);
	defer free(after);
	assert(peak(after[2400..]) == 0, "silent after stop");
}

fn void ui_sounds_and_master_volume() @test
{
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	a.ui_sound(COMBO_BREAK);
	float[] l = render_left(a, SR / 2);
	defer free(l);
	float loud = peak(l);
	assert(loud > 0.05f);
	a.set_master_volume(0.5f);
	a.ui_sound(COMBO_BREAK);
	float[] quiet = render_left(a, SR / 2);
	defer free(quiet);
	float q = peak(quiet);
	assert(math::abs(q - loud * 0.5f) < loud * 0.05f, "half volume: %f vs %f", q, loud);
}

fn String? test_soundfont()
{
	// The small General MIDI SoundFont keeps the test fast; skip if it isn't installed.
	String p = "/usr/share/soundfonts/freepats-general-midi.sf2";
	if (!file::is_file(p)) return io::FILE_NOT_FOUND~;
	return p;
}

fn void synth_plays_and_releases_notes() @test
{
	String? sf = test_soundfont();
	if (catch sf) return;
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	assert(a.synth.load(sf));
	float[] silence = render_left(a, SR / 10);
	defer free(silence);
	assert(peak(silence) == 0);
	a.note_on(0, 60, 110);
	float[] on = render_left(a, SR / 2);
	defer free(on);
	assert(peak(on) > 0.01f, "note sounds (peak %f)", peak(on));
	a.note_off(0, 60);
	float[] released = render_left(a, SR * 3);
	defer free(released);
	assert(peak(released[SR * 2 ..]) < peak(on) * 0.05f, "note decays after release");
}

<* The score's channels lie above MIDI's 16: live input on any channel leaves them alone. *>
fn void score_channels_are_out_of_reach_of_live_input() @test
{
	assert(play::CHANNEL_RIGHT >= 16 && play::CHANNEL_LEFT >= 16 && play::CHANNEL_LEFT < audio::SYNTH_CHANNELS);
	String? sf = test_soundfont();
	if (catch sf) return;
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	assert(a.synth.load(sf));
	a.note_on(play::CHANNEL_LEFT, 60, 110);
	// A keyboard bending its own channels (all 16) as far as it goes.
	for (char ch = 0; ch < 16; ch++) assert(a.live_midi.push({ .kind = PITCH_BEND, .channel = ch, .bend = 8191 }));
	float[] on = render_left(a, SR / 2);
	defer free(on);
	assert(peak(on) > 0.01f, "a score channel above 15 sounds (peak %f)", peak(on));
	int bend = -1;
	audio::fluid_synth_get_pitch_bend(a.synth.synth, play::CHANNEL_LEFT, &bend);
	assert(bend == 8192, "the score channel is not bent: %d", bend);
}

<* D365: a channel played along gets its instrument, a missing one the nearest of its family; the drum channel a kit. *>
fn void backing_channels_get_their_instruments() @test
{
	assert(play::BACKING_CHANNEL + 15 < audio::SYNTH_CHANNELS);
	String? sf = test_soundfont();
	if (catch sf) return;
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	assert(a.synth.load(sf));
	// freepats has no String Ensemble 1 (48); Synth Strings 1 (50) is the nearest of its family it has.
	char strings = play::BACKING_CHANNEL + 1;
	a.commands.push({ .kind = PROGRAM, .channel = strings, .a = 48 });
	a.commands.push({ .kind = PROGRAM, .channel = play::BACKING_CHANNEL + 9, .a = 0, .b = 1 });
	a.note_on(strings, 60, 110);
	float[] on = render_left(a, SR / 2);
	defer free(on);
	assert(peak(on) > 0.01f, "the strings sound (peak %f)", peak(on));
	CInt font;
	CInt bank;
	CInt program;
	audio::fluid_synth_get_program(a.synth.synth, strings, &font, &bank, &program);
	assert(program >= 48 && program < 56 && program != 48 && bank == 0, "a string instrument: %d:%d", bank, program);
	a.note_off(strings, 60);
	a.note_on(play::BACKING_CHANNEL + 9, 38, 110); // a snare
	float[] drum = render_left(a, SR / 4);
	defer free(drum);
	assert(peak(drum) > 0.01f, "the drum kit sounds (peak %f)", peak(drum));
	audio::fluid_synth_get_program(a.synth.synth, play::BACKING_CHANNEL + 9, &font, &bank, &program);
	assert(bank == 128, "a drum kit: bank %d", bank);
}

fn void live_midi_reaches_the_synth() @test
{
	String? sf = test_soundfont();
	if (catch sf) return;
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	assert(a.synth.load(sf));
	assert(a.live_midi.push({ .kind = NOTE_ON, .channel = 0, .data1 = 64, .data2 = 100 }));
	float[] l = render_left(a, SR / 4);
	defer free(l);
	assert(peak(l) > 0.01f);
}

fn void audio_clock_maps_monotonic_time() @test
{
	AudioClock c;
	c.init(48000);
	c.publish(48000, 1_000_000_000);
	assert(c.frames_at(1_000_000_000) == 48000);
	assert(c.frames_at(1_500_000_000) == 72000);
	assert(c.frames_at(500_000_000) == 24000);
	ulong f;
	long m;
	c.snapshot(&f, &m);
	assert(f == 48000 && m == 1_000_000_000);
}

fn void null_device_runs_callbacks_and_clock() @test
{
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init(NULL)!!;
	assert(a.backend_name() == "Null", "backend %s", a.backend_name());
	thread::sleep_ms(300);
	assert(a.callbacks.load() > 5, "callbacks: %d", a.callbacks.load());
	// The clock follows real time: ~300 ms worth of frames (generous bounds for scheduling noise).
	double secs = a.clock.seconds_now();
	assert(secs > 0.2 && secs < 0.6, "clock %f s", secs);
}

fn void scheduled_commands_apply_at_their_frame() @test
{
	Audio* a = mem::new(Audio);
	defer { a.destroy(); free(a); }
	a.init_offline(SR)!!;
	// Out of order on purpose; a frame in the middle of a 256-frame device block.
	a.schedule({ .kind = CLICK, .a = 0 }, 30000);
	a.schedule({ .kind = CLICK, .a = 1 }, 1000);
	float[] l = render_left(a, 40000);
	defer free(l);
	assert(peak(l[0:1000]) == 0, "nothing before frame 1000");
	assert(peak(l[1000:4]) > 0, "the click starts exactly at frame 1000");
	assert(peak(l[5000:25000]) == 0 && peak(l[30000:4]) > 0, "the second at frame 30000");
	// Cleared before it is due: never heard.
	a.schedule({ .kind = CLICK, .a = 1 }, 60000);
	a.clear_scheduled();
	float[] later = render_left(a, 30000);
	defer free(later);
	assert(peak(later[5000..]) == 0, "cleared");
}

