// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::gfx::png, mtrain::store, mtrain::store::paths, mtrain::store::dirs, mtrain::ui, mtrain::midi, mtrain::audio, mtrain::i18n, mtrain::bind, mtrain::library, mtrain::play, mtrain::stats;
import std::io, std::math, std::thread, std::os::env, std::time::clock, std::sort, std::collections::list;

<* Command-line options (PV10). *>
struct Options
{
	String selftest;   // start on this screen; "" = hub
	String screenshot; // write a PNG of the last frame here
	int frames;        // exit after this many frames (0 = run until closed)
	int width, height;
	bool null_audio;   // use the silent audio device (default for --selftest, so tests make no sound)
	bool real_audio;   // force the real device even with --selftest
	String audio_backend; // --audio-backend default|alsa|pulse|jack|wasapi|dsound
	String inspect;       // --inspect <file>: print an import summary and exit
	String browse;        // --browse <dir>: open the file browser there at startup (screenshots)
	String choose_sf;     // --choose-soundfont <dir>: open the SoundFont chooser there at startup (screenshots)
	int audio_period;     // --audio-period N, --audio-periods N: buffer experiments (0 = default)
	int audio_periods;
	bool audio_stress;    // --audio-stress: keep the synth busy with big chords, print callback timing at exit
	String sheet;         // --sheet <file>: the sheet test screen shows this file
	String play;          // --play <file>: open it on the play screen (a file in the library uses its piece.ini)
	String play_start;    // --play-start wait|listen|play: start at once, both hands waiting or played, or the right hand on Play (self-tests, development)
	bool play_bot;        // --play-bot: presses the Play hand's notes with made-up timing errors (self-tests of the live view)
	bool history;         // --history (with --play): open the piece's history screen instead of playing (self-tests)
	bool calibrate;       // --calibrate: open the calibration wizard (self-tests)
	bool cal_bot;         // --cal-bot (with --calibrate): taps along by itself (self-tests)
	bool sight_start;     // --sight-start (with --selftest sight): start a round at once (self-tests)
	bool profile_menu;    // --profile-menu: the main menu with the profile dropdown open (self-tests)
	bool sight_bot;       // --sight-bot (with --sight-start): plays the prompts by itself, some wrong first (self-tests)
	String play_info;     // --play-info <what>: open the symbol info of the first such symbol (D178; self-tests)
	bool play_bar;        // --play-bar: open the control bar as Enter does (D212; self-tests)
	String pick_color;    // --pick-color <key>: open the colour picker on this theme colour (D188; self-tests)
	int sheet_measure;    // --sheet-measure N: start the sheet test screen at measure N
	bool frame_report;    // --frame-report: at exit, print how long frames took (building them, the swap; profiling)
}

fn Options parse_args(String[] args)
{
	Options o = { .width = 1280, .height = 720 };
	for (sz i = 1; i < args.len; i++)
	{
		String a = args[i];
		bool has_next = i + 1 < args.len;
		switch (a)
		{
			case "--selftest": if (has_next) o.selftest = args[++i];
			case "--screenshot": if (has_next) o.screenshot = args[++i];
			case "--frames": if (has_next) o.frames = args[++i].to_int() ?? 0;
			case "--null-audio": o.null_audio = true;
			case "--real-audio": o.real_audio = true;
			case "--audio-backend": if (has_next) o.audio_backend = args[++i];
			case "--inspect": if (has_next) o.inspect = args[++i];
			case "--browse": if (has_next) o.browse = args[++i];
			case "--choose-soundfont": if (has_next) o.choose_sf = args[++i];
			case "--audio-period": if (has_next) o.audio_period = args[++i].to_int() ?? 0;
			case "--audio-periods": if (has_next) o.audio_periods = args[++i].to_int() ?? 0;
			case "--audio-stress": o.audio_stress = true;
			case "--sheet": if (has_next) o.sheet = args[++i];
			case "--play": if (has_next) o.play = args[++i];
			case "--play-start": if (has_next) o.play_start = args[++i];
			case "--play-info": if (has_next) o.play_info = args[++i];
			case "--play-bar": o.play_bar = true;
			case "--frame-report": o.frame_report = true;
			case "--play-bot": o.play_bot = true;
			case "--history": o.history = true;
			case "--calibrate": o.calibrate = true;
			case "--cal-bot": o.cal_bot = true;
			case "--sight-start": o.sight_start = true;
			case "--sight-bot": o.sight_bot = true;
			case "--profile-menu": o.profile_menu = true;
			case "--pick-color": if (has_next) o.pick_color = args[++i];
			case "--sheet-measure": if (has_next) o.sheet_measure = args[++i].to_int() ?? 0;
			case "--size":
				if (has_next)
				{
					String[] parts = args[++i].tsplit("x");
					if (parts.len == 2)
					{
						o.width = parts[0].to_int() ?? 1280;
						o.height = parts[1].to_int() ?? 720;
					}
				}
			default:
				io::eprintfn("unknown argument: %s", a);
		}
	}
	if (o.selftest.len > 0 && o.frames == 0) o.frames = 3;
	if (o.selftest.len > 0 && !o.real_audio) o.null_audio = true;
	return o;
}

<* mtrain's screens. SHEET_TEST is only for self-tests (--selftest sheet, D333). *>
enum Screen : char (String name, String title)
{
	MENU { "menu", "Main menu" },     // D124/D174
	SONGS { "songs", "Song select" }, // D80/D122
	MIDI_MONITOR { "midi", "MIDI monitor" },
	AUDIO_TEST { "audio", "Audio & metronome" },
	SETTINGS { "settings", "Settings & storage" },
	BINDINGS { "bindings", "Bindings" },
	SHEET_TEST { "sheet", "Sheet music" },
	PLAY { "play", "Play" },        // milestone 2 step 2; reached from song select
	HISTORY { "history", "History" }, // M3 step 3 (D218): a piece's runs, from song select or the results
	CALIBRATE { "calibrate", "Calibration" }, // M3 step 4 (D72): from Settings → Timing
	SIGHT { "sight", "Sight-reading" },       // D295: from the main menu
}

fn String Screen.label(self) => i18n::tr(string::tformat("screen.%s", self.name));

struct App
{
	Options opt;
	Settings settings;      // step f, ~/.config/mtrain/settings.ini
	String config_dir;
	String data_dir;
	String profile_dir;      // D310: data/profiles/<id> of the profile playing
	String resource_dir;
	SettingsScreenState settings_screen;
	Language[] languages;    // D284: those in resources/i18n, for the list in Settings
	KeyboardsState keyboards; // D195: MIDI keyboards seen, their ranges being detected
	Bindings bindings;      // step g, ~/.config/mtrain/bindings.ini
	BindingsScreenState bindings_screen;
	Library library;        // step h, ~/.local/share/mtrain/songs
	SongSelect songs;       // milestone 2 step 6
	SightScreen sight;      // D295
	ProfileMenu profiles;   // D312/D314: the main menu's profile dropdown
	Screen last_screen;     // the screen of the previous frame
	FileBrowser browser;    // D87 in-app file browser (modal)
	SoundfontCopy sf_copy;  // D356: a chosen SoundFont being copied into <data>/soundfonts
	SheetTestState sheet_test; // milestone 2 step 1
	PlayScreen play_screen;    // milestone 2 step 2
	History history;           // M3 step 3: every finished rated run (runs.csv, D221)
	HistoryScreen history_screen;
	Calibration calib;         // M3 step 4: the calibration wizard (D72)
	Window* win;
	Renderer r;
	Fonts fonts;
	Ui ui;
	FrameLimiter limiter;
	List{float[2]} frame_report; // --frame-report: per frame, ms building it and ms in the swap
	double[6] fill_report;       // --frame-report: sums of the renderer's area per kind, quads and draw calls
	FrameClock frame_clock;  // with vsync: even frame times (the swaps return unevenly)
	long frame_ns;           // the time this frame is drawn for (monotonic ns; 0 before the first and in the background)
	ScreenAwake awake;       // D268: the monitor stays on while the piano is in use
	double[2] awake_pos;     // the playheads (run, song select's preview) at the last frame
	Screen screen;
	int frame;
	double last_time;
	float dt;
	// Display settings (will move into settings storage, step f).
	int fps_cap;          // 0 = uncapped
	float ui_scale_mult;  // D61 manual multiplier on top of the monitor content scale
	float[240] frame_ms; // the FPS counter's graph
	int frame_ms_pos;
	// MIDI (step d)
	Midi* midi;             // null if the sequencer could not be opened
	MidiLog midi_log;
	// Audio (step e)
	Audio* audio;           // null if no output device could be opened
	AudioTestState audio_test;
	double stress_last;     // --audio-stress
	int stress_n;
}

fn int run(String[] args)
{
	App app;
	app.opt = parse_args(args);
	if (app.opt.inspect.len) return inspect_file(app.opt.inspect);
	if (catch err = app.init())
	{
		io::eprintfn("mtrain failed to start: %s", err);
		return 1;
	}
	app.main_loop();
	app.destroy();
	return 0;
}

fn void? App.init(&self)
{
	$if env::ANDROID:
		// Everything lives in the app's internal storage; fonts and translations come from the APK.
		String storage = gfx::app_storage_dir(tmem)!;
		paths::set_root(storage);
		gfx::unpack_resources(string::tformat("%s/resources", storage), "bundled/")!;
	$endif
	self.config_dir = paths::dir(mem, CONFIG)!;
	self.data_dir = paths::dir(mem, DATA)!;
	self.resource_dir = paths::resource_dir(mem)!;
	self.settings.load(self.config_dir);
	self.bindings.init();
	self.bindings.load(self.config_dir);
	self.bindings_screen.capturing = -1;
	self.library.init(self.data_dir)!;
	self.profile_dir = "".copy(mem);
	self.profile_open_startup()!;
	self.history.load(self.profile_dir);
	self.calib.errs.init(mem);
	self.songs.init();
	self.browser.init();
	self.languages = i18n::languages(self.resource_dir);
	self.win = gfx::create("mtrain", self.opt.width, self.opt.height)!;
	self.awake.init();
	self.r.init()!;
	self.r.count_area = self.opt.frame_report;
	self.fonts.load()!;
	self.ui.init(&self.r, &self.fonts.regular, &self.fonts.semibold, &self.fonts.bold);
	self.ui.clipboard_window = self.win;
	// Touch behaviour (drag to scroll, long press): Android; on desktop with MTRAIN_TOUCH=1 to try it with the mouse.
	self.ui.touch = gfx::TOUCH || (env::tget_var("MTRAIN_TOUCH") ?? "") == "1";
	self.apply_language();
	self.bindings.context = MENU; // D100: no play modes yet, so menus are always active
	self.midi = mem::new(Midi);
	if (catch err = self.midi.init("mtrain", &midi_source_filter, &self.settings, self.settings.auto_connect))
	{
		io::eprintfn("MIDI unavailable: %s", err);
		free(self.midi);
		self.midi = null;
	}
	self.midi_log.init();
	self.update_blocked_notes();
	self.audio = mem::new(Audio);
	Backend backend = DEFAULT;
	String wanted = self.opt.audio_backend.len ? self.opt.audio_backend : self.settings.audio_backend;
	foreach (b : Backend::values)
	{
		if (b.name == wanted) backend = b;
	}
	if (self.opt.null_audio) backend = NULL;
	uint period = self.opt.audio_period > 0 ? (uint)self.opt.audio_period : audio::DEFAULT_PERIOD;
	uint periods = self.opt.audio_periods > 0 ? (uint)self.opt.audio_periods : audio::DEFAULT_PERIODS;
	if (catch err = self.audio.init(backend, audio::DEFAULT_SAMPLE_RATE, period, periods))
	{
		io::eprintfn("audio unavailable: %s", err);
		free(self.audio);
		self.audio = null;
	}
	else
	{
		io::printfn("audio: %s, %s, %d Hz, %d x %d frames (%.1f ms)", self.audio.backend_name(), self.audio.device_name(),
		            self.audio.sample_rate, self.audio.period, self.audio.periods, self.audio.buffer_latency_ms());
		String sf = self.settings.soundfont == "auto" ? audio::default_soundfont(paths::join(tmem, self.data_dir, "soundfonts"))
		                                              : self.settings.soundfont;
		if (sf.len > 0) self.audio.synth.load_async(sf);
		self.apply_audio_settings();
		if (self.midi)
		{
			// Live playing: the MIDI thread also feeds the synth directly (lowest latency).
			self.midi.to_audio = &self.audio.live_midi;
			self.midi.audio_enabled.store(true);
		}
	}
	self.audio_test.init();
	self.apply_display_settings();
	self.apply_theme();
	if (self.settings.window_mode == BORDERLESS) self.win.set_borderless(true);
	self.screen = MENU;
	foreach (s : Screen::values)
	{
		if (s.name == self.opt.selftest) self.screen = s;
	}
	if (self.opt.play.len)
	{
		// A file in the library keeps its per-piece data (setup, segments) in its folder's piece.ini.
		@pool()
		{
			String dir = dirs::parent(dirs::normalize(tmem, self.opt.play));
			dir = file::is_file(paths::join(tmem, dir, "piece.ini")) ? dir : "";
			if (self.opt.history)
			{
				if (self.play_load(self.opt.play, dir)) self.history_open(SONGS);
			}
			else
			{
				self.play_open(self.opt.play, dir);
			}
		};
		if (self.opt.play_start.len && self.play_screen.loaded)
		{
			HandMode m = self.opt.play_start == "listen" ? HandMode.LISTEN : HandMode.WAIT;
			self.screen = SONGS; // the setup is song select's (D240)
			self.play_set_hand(RIGHT, m);
			self.play_set_hand(LEFT, m);
			if (self.opt.play_start == "play")
			{
				self.play_set_hand(RIGHT, PLAY);
				self.play_set_hand(LEFT, LISTEN);
			}
			self.play_start_run();
		}
		if (self.opt.play_info.len)
		{
			self.play_pause_menu(); // D243: while paused
			self.info_open_first(self.opt.play_info);
		}
		if (self.opt.play_bar && self.play_screen.loaded) self.play_bar_open();
	}
	if (self.opt.calibrate) self.cal_open();
	if (self.screen == SIGHT)
	{
		self.sight_open();
		if (self.opt.sight_start)
		{
			self.sight_start();
			if (!self.sight.round.setup.hidden_notes()) self.sight.ready_until = 0; // the first prompt at once (D398: but the look at the row)
		}
	}
	if (self.opt.pick_color.len)
	{
		self.screen = SETTINGS;
		foreach (i, key : store::THEME_KEYS) if (key == self.opt.pick_color) self.picker_start((int)i);
	}
	if (self.opt.browse.len)
	{
		free(self.settings.last_folder);
		self.settings.last_folder = self.opt.browse.copy(mem);
		self.open_file_browser();
	}
	if (self.opt.choose_sf.len)
	{
		free(self.settings.last_folder);
		self.settings.last_folder = self.opt.choose_sf.copy(mem);
		self.open_soundfont_browser();
	}
	self.last_time = gfx::time();
}

<* --frame-report: mean, median and 95th percentile of building a frame and of its swap, the first 30 frames left out
   (loading, glyph atlas). *>
fn void App.print_frame_report(&self)
{
	sz skip = 30;
	if (self.frame_report.len() <= skip) return;
	float[2][] all = self.frame_report.array_view()[skip..];
	foreach (k, what : (String[2]){ "build", "swap" })
	{
		float[] v = mem::new_array(float, all.len);
		defer free(v);
		double sum = 0;
		foreach (i, f : all)
		{
			v[i] = f[k];
			sum += f[k];
		}
		sort::quicksort(v);
		io::printfn("frame %s: mean %.2f ms, median %.2f, p95 %.2f, max %.2f (%d frames)", what, sum / v.len, v[v.len / 2],
		            v[v.len * 95 / 100], v[v.len - 1], v.len);
	}
	double n = self.frame_report.len();
	double screen = (double)self.win.fb_w * self.win.fb_h;
	io::printfn("frame fill (screens' worth of pixels per frame): solid %.2f, rounded %.2f, glyphs %.2f, texture %.2f; %.0f quads, %.1f draw calls",
	            self.fill_report[0] / n / screen, self.fill_report[1] / n / screen, self.fill_report[2] / n / screen,
	            self.fill_report[3] / n / screen, self.fill_report[4] / n, self.fill_report[5] / n);
}

fn void App.destroy(&self)
{
	if (self.opt.frame_report)
	{
		self.print_frame_report();
		self.frame_report.free();
	}
	if (self.opt.audio_stress && self.audio)
	{
		io::printfn("audio stress: %d callbacks, longest %.3f ms of a %.2f ms period", self.audio.callbacks.load(),
		            self.audio.callback_ns_max.load() / 1e6, self.audio.period * 1000.0 / self.audio.sample_rate);
	}
	// Order matters: the MIDI thread feeds the audio engine, so stop it first, then the audio device.
	if (self.midi)
	{
		self.midi.audio_enabled.store(false);
		self.midi.destroy();
		free(self.midi);
		self.midi = null;
	}
	if (self.audio)
	{
		self.audio.destroy();
		free(self.audio);
		self.audio = null;
	}
	self.midi_log.free();
	if (self.browser.is_open) self.sync_browser_settings();
	self.browser.free();
	self.sf_copy.abort();
	self.sheet_test.free();
	self.play_log_practice(); // D222: a run going on when mtrain closes
	self.play_screen.free();
	// Settings changed through hot keys or screens (F11, MIDI sources, ...) persist across runs.
	if (catch err = self.settings.save(self.config_dir, self.profile_dir)) io::eprintfn("saving settings failed: %s", err);
	if (catch err = self.bindings.save(self.config_dir)) io::eprintfn("saving bindings failed: %s", err);
	self.bindings.free();
	self.songs.free();
	self.library.free();
	self.sight.free();
	self.profiles.free();
	self.history.free();
	self.calib.errs.free();
	i18n::free_languages(self.languages);
	i18n::unload();
	if (self.settings_screen.color_text_init)
	{
		foreach (&d : self.settings_screen.color_text) d.free();
	}
	if (self.settings_screen.status.ptr) free(self.settings_screen.status);
	self.keyboards.free();
	free_openers();
	self.ui.destroy();
	self.fonts.destroy();
	self.r.destroy();
	self.awake.destroy();
	self.win.destroy();
	self.settings.free_strings();
	free(self.config_dir);
	free(self.data_dir);
	free(self.profile_dir);
	free(self.resource_dir);
}

<*
 Logical units -> pixels. On a touch screen the system's scale is capped so the window is at least 1280 x 720 units,
 the size every screen is laid out for (a phone in landscape would otherwise get about 900 x 400).
*>
fn float App.scale(&self)
{
	float s = self.win.content_scale;
	if (gfx::TOUCH && self.win.fb_w > 0 && self.win.fb_h > 0)
	{
		s = math::min(s, math::min((float)self.win.fb_w / 1280.0f, (float)self.win.fb_h / 720.0f));
	}
	return s * self.ui_scale_mult;
}

fn void App.main_loop(&self)
{
	while (!self.win.should_close())
	{
		self.win.poll();
		if (self.win.went_background) self.enter_background();
		if (self.win.background)
		{
			// Android: nothing is visible; keep MIDI flowing (connections stay open) but draw nothing.
			self.frame_ns = 0;
			self.update_midi();
			thread::sleep_ms(50);
			continue;
		}
		if (self.win.came_back)
		{
			self.last_time = gfx::time();
			if (self.audio)
			{
				if (catch err = self.audio.resume()) io::eprintfn("audio did not come back: %s", err);
			}
		}
		// With vsync the frame is drawn for an evened-out time (FrameClock); every clock read this frame uses it.
		self.frame_clock.set(self.settings.vsync, self.win.refresh_hz());
		long measured = (long)clock::now();
		self.frame_ns = self.frame_clock.tick(measured);
		double now = gfx::time() + (double)(self.frame_ns - measured) / 1e9;
		self.dt = (float)math::clamp(now - self.last_time, 0.0, 0.25);
		self.last_time = now;
		self.frame_ms[self.frame_ms_pos] = self.dt * 1000;
		self.frame_ms_pos = (self.frame_ms_pos + 1) % (int)self.frame_ms.len;

		long build_start = (long)clock::now();
		self.handle_global_keys();
		self.update_midi();
		if (self.opt.audio_stress) self.audio_stress_step(now);
		self.run_actions();
		self.reap_openers(); // D189: folder openers that have finished
		self.poll_soundfont_copy();
		self.handle_dropped_files();
		float scale = self.scale();
		self.ui.feed_events(self.win.events.array_view(), scale, (float)self.win.mouse_x, (float)self.win.mouse_y);
		// Android: the on-screen keyboard is up while a text field has focus.
		self.win.set_text_input(self.ui.wants_keyboard());

		bool last;
		// Everything allocated with the temp allocator during a frame is released at its end.
		@pool()
		{
			self.r.set_area(self.win.full_w, self.win.full_h, self.win.safe_x, self.win.safe_y, self.win.fb_w, self.win.fb_h);
			self.r.begin_frame(self.win.fb_w, self.win.fb_h, scale, self.ui.theme.bg_bottom);
			self.ui.begin_frame(now, self.dt);
			self.draw_screen();
			self.draw_fps();
			self.ui.end_frame();
			self.frame++;
			last = self.opt.frames > 0 && self.frame >= self.opt.frames;
			self.r.end_frame();
			if (last && self.opt.screenshot.len > 0) self.write_screenshot();
			// Self-tests: content sticking out of a panel is a layout bug (scripts/selftest.sh fails on this line).
			if (last && self.ui.overflows > 0) io::eprintfn("layout: content overflows %d panel(s)", self.ui.overflows);
		};
		self.keep_screen_awake(now);
		long swap_start = (long)clock::now();
		self.win.swap();
		if (self.opt.frame_report)
		{
			if (!self.frame_report.allocator) self.frame_report.init(mem);
			self.frame_report.push({ (float)(swap_start - build_start) / 1e6f, (float)((long)clock::now() - swap_start) / 1e6f });
			for (int k = 0; k < 4; k++) self.fill_report[k] += self.r.area[k];
			self.fill_report[4] += self.r.quads;
			self.fill_report[5] += self.r.draw_calls;
		}
		if (last) break;
		self.limiter.wait();
	}
}

<*
 Android is putting mtrain in the background (or ending it): a run pauses (its pause menu waits), song select's preview
 stops where it is, the audio stream closes (reopened on coming back), and the settings and bindings are saved, since the system may end the app without asking.
*>
fn void App.enter_background(&self)
{
	if (self.screen == PLAY && self.play_screen.has_session && self.play_screen.panel == NONE) self.play_pause_menu();
	if (self.screen == SONGS && !self.songs.preview_paused) self.songs_toggle_preview();
	if (self.audio) self.audio.suspend(); // D345: no stream left running for the system to kill
	if (catch err = self.settings.save(self.config_dir, self.profile_dir)) io::eprintfn("saving settings failed: %s", err);
	if (catch err = self.bindings.save(self.config_dir)) io::eprintfn("saving bindings failed: %s", err);
}

<*
 D268: while the music moves (a run or song select's preview) the monitor stays on. A run that is paused or waiting
 for the player's next chord doesn't move, so it sleeps if they walk away; their MIDI input counts by itself
 (update_midi).
*>
fn void App.keep_screen_awake(&self, double now)
{
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	bool run = self.screen == PLAY && p.has_session && p.ses.running();
	bool preview = self.screen == SONGS && ss.has_session && ss.ses.running();
	double[2] pos = { run ? p.ses.pos : 0, preview ? ss.ses.pos : 0 };
	if ((run && pos[0] != self.awake_pos[0]) || (preview && pos[1] != self.awake_pos[1])) self.awake.music_running(now);
	self.awake_pos = pos;
	self.awake.update(now);
}

<* Keyboard -> bindings (D16). While a text field has focus, keys type instead of triggering actions. *>
fn void App.handle_global_keys(&self)
{
	foreach (&ev : self.win.events)
	{
		// D104: while searching, typing goes to the search; it is hidden from bindings and widgets.
		if (self.ui.search_active && self.ui.search_feed(ev))
		{
			ev.consumed = true;
			continue;
		}
		// D320: the mouse's side buttons go to the bindings (also while a text field has the keys).
		if (ev.kind == MOUSE_BUTTON && ev.key >= bind::FIRST_MOUSE_BUTTON && ev.key <= bind::LAST_MOUSE_BUTTON)
		{
			if (self.bindings_screen.capturing >= 0)
			{
				if (ev.action == (int)gfx::PRESS) self.capture_mouse(ev);
			}
			else if (!self.browser.is_open)
			{
				self.bindings.handle_mouse(ev.key, ev.action, ev.mods);
			}
			ev.consumed = true;
			continue;
		}
		if (ev.kind != KEY) continue;
		if (self.bindings_screen.capturing >= 0)
		{
			self.capture_key(ev);
			continue;
		}
		// Pause/back works in song select although a text field has the keys; keys that type stay with the field.
		if (self.screen == SONGS && !self.browser.is_open && ev.action != (int)gfx::RELEASE &&
		    !ui::types_text(ev.key, ev.mods) && self.bindings.key_matches(PAUSE_BACK, ev.key, ev.mods))
		{
			ev.consumed = true;
			self.bindings.handle_key(ev.key, ev.action, ev.mods);
			continue;
		}
		// Keys type into a focused text field instead; the file browser handles its own keys (D91). Releases always
		// reach the bindings (an action held down, D234, must not stay held).
		if (ev.action != (int)gfx::RELEASE && (self.ui.focus != 0 || self.browser.is_open)) continue;
		self.bindings.handle_key(ev.key, ev.action, ev.mods);
	}
}

<* Handles the actions fired this frame (keyboard and MIDI), then clears the list. *>
fn void App.run_actions(&self)
{
	foreach (a : self.bindings.fired)
	{
		self.bindings_screen.note_fired(a);
		switch (a)
		{
			case SHEET_ZOOM_IN: self.settings.sheet_zoom = math::min(store::SHEET_ZOOM_MAX, self.settings.sheet_zoom * 1.1f);
			case SHEET_ZOOM_OUT: self.settings.sheet_zoom = math::max(store::SHEET_ZOOM_MIN, self.settings.sheet_zoom / 1.1f);
			case TOGGLE_FPS: // D109
				self.settings.show_fps = !self.settings.show_fps;
			case TOGGLE_FULLSCREEN:
				self.win.set_borderless(!self.win.borderless);
				self.settings.window_mode = self.win.borderless ? BORDERLESS : WINDOWED;
			case PAUSE_BACK:
				if (self.browser.is_open)
				{
					self.close_file_browser();
				}
				else if (self.screen == PLAY)
				{
					self.play_back();
				}
				else if (self.screen == SONGS)
				{
					self.songs_back();
				}
				else if (self.screen == HISTORY)
				{
					self.screen = self.history_screen.back;
				}
				else if (self.screen == CALIBRATE)
				{
					self.cal_cancel();
				}
				else if (self.screen == SIGHT && (self.ui.focus == 0 || self.sight.running()))
				{
					self.sight_back();
				}
				else if (self.screen == MENU && self.profiles_back())
				{
					// D314: the dropdown closed (or its field, or the right-click menu)
				}
				else if (self.screen == SETTINGS && self.settings_screen.picker_open && self.ui.focus == 0)
				{
					self.settings_screen.picker_open = false; // D188: Esc closes the colour picker first
				}
				else if (self.screen != MENU && self.ui.focus == 0)
				{
					self.ui.nav_focus = self.ui.id("");
					self.screen = self.screen.back();
				}
			// D98/D99: menu navigation (the bindings only fire these in the MENU context, D100).
			case NAV_UP: self.ui.nav(UP);
			case NAV_DOWN: self.ui.nav(DOWN);
			case NAV_LEFT: self.ui.nav(LEFT);
			case NAV_RIGHT: self.ui.nav(RIGHT);
			case NAV_NEXT: self.ui.nav(NEXT);
			case NAV_PREV: self.ui.nav(PREV);
			case NAV_CONFIRM: self.ui.nav_confirm();
			case SEARCH_FORWARD: self.ui.search_again(true);
			case SEARCH_BACKWARD: self.ui.search_again(false);
			case PLAY_PAUSE:
			case CONTROL_BAR:
			case RESTART:
			case TEMPO_UP:
			case TEMPO_DOWN:
			case METRONOME_TOGGLE:
			case CYCLE_HANDS:
			case SET_SEGMENT_START: // practice (step 5): bars, segments
			case SET_SEGMENT_END:
			case SAVE_LOOP_AS_SEGMENT:
			case PREV_BAR:
			case NEXT_BAR:
			case PREV_SEGMENT:
			case NEXT_SEGMENT:
			case JUMP_SEGMENT_1: case JUMP_SEGMENT_2: case JUMP_SEGMENT_3: case JUMP_SEGMENT_4: case JUMP_SEGMENT_5:
			case JUMP_SEGMENT_6: case JUMP_SEGMENT_7: case JUMP_SEGMENT_8: case JUMP_SEGMENT_9:
				if (self.screen == PLAY) self.play_action(a);
				if (self.screen == SONGS) self.songs_action(a); // the setup (D240), through MIDI bindings
			default:
				break; // views: later
		}
	}
	self.bindings.fired.clear();
}

<*
 D100/D114: switches between menu and play bindings; the silenced notes follow the active actions. play_below
 (D214, MENU only): the play actions whose triggers the menu doesn't use stay active.
*>
fn void App.set_binding_context(&self, bind::Context c, bool play_below = false)
{
	play_below = play_below && c == MENU;
	if (self.bindings.context == c && self.bindings.play_below == play_below) return;
	self.bindings.context = c;
	self.bindings.play_below = play_below;
	self.update_blocked_notes();
}

<* --audio-stress: a new 12-note chord spread over the keyboard every 150 ms, held with the pedal (dev tool). *>
fn void App.audio_stress_step(&self, double now)
{
	if (!self.audio || !self.audio.synth.ready() || now - self.stress_last < 0.15) return;
	self.stress_last = now;
	self.stress_n++;
	self.audio.control(0, 64, 127);
	for (int i = 0; i < 12; i++) self.audio.note_on(0, (char)(24 + (self.stress_n * 7 + i * 6) % 72), (char)(70 + i * 3));
}

fn void App.update_blocked_notes(&self)
{
	if (!self.midi) return;
	ulong[32] bits;
	self.bindings.bound_notes(&bits);
	self.midi.set_blocked_notes(&bits);
}

fn void App.write_screenshot(&self)
{
	char[] pixels = self.r.read_pixels(mem);
	defer free(pixels);
	if (catch err = png::write_rgba(self.opt.screenshot, self.win.fb_w, self.win.fb_h, pixels))
	{
		io::eprintfn("screenshot failed: %s", err);
		return;
	}
	io::printfn("screenshot written: %s (%dx%d)", self.opt.screenshot, self.win.fb_w, self.win.fb_h);
}

fn void App.draw_screen(&self)
{
	// D88: the file browser is modal; the screen below it gets no input.
	bool modal = self.browser.is_open;
	UiInput saved;
	if (modal) saved = self.ui.suspend_input();
	// Leaving song select stops its preview.
	if (self.last_screen == SONGS && self.screen != SONGS)
	{
		self.songs_leave();
		self.songs.entered = false;
	}
	self.last_screen = self.screen;
	switch (self.screen)
	{
		case MENU: self.draw_main_menu();
		case SONGS: self.draw_song_select();
		case MIDI_MONITOR: self.draw_midi_monitor();
		case AUDIO_TEST: self.draw_audio_test();
		case SETTINGS: self.draw_settings();
		case BINDINGS: self.draw_bindings();
		case SHEET_TEST: self.draw_sheet_test();
		case PLAY: self.draw_play();
		case HISTORY: self.draw_history();
		case CALIBRATE: self.draw_calibrate();
		case SIGHT: self.draw_sight();
	}
	// D240: in song select the setup's play actions stay available (D214's rule: the menu wins a shared trigger).
	if (self.screen != PLAY && !(self.screen == SIGHT && self.sight.running())) self.set_binding_context(MENU, self.screen == SONGS);
	if (self.screen != PLAY && self.screen != MENU && !self.ui.touch) // on the play screen Esc pauses
	{
		self.r.text(&self.fonts.regular, i18n::tr("common.back_hint"), self.r.view_w - 170, self.r.view_h - 30, 15,
		            self.ui.theme.text_dim);
	}
	else if (self.screen != PLAY && self.screen != MENU && !modal)
	{
		// Touch: the hint becomes a button, as fullscreen Android hides the system back button behind a swipe.
		Ui* u = &self.ui;
		String label = i18n::tr("common.back_button");
		float w = u.font.measure(label, 17) + 36;
		gfx::Rect r = { self.r.view_w - w - 20, self.r.view_h - 50, w, 40 };
		ulong id = u.id("##touch_back");
		if (u.clickable(id, r, label)) self.bindings.fired.push(PAUSE_BACK);
		bool over = u.mouse_over(r);
		self.r.rounded_rect(r, 20, u.theme.panel_hover.with_alpha(over ? 0.9f : 0.6f));
		u.text_in(u.font, label, r, 17, u.theme.text, 0.5f);
	}
	if (modal)
	{
		self.ui.resume_input(saved);
		self.draw_file_browser();
	}
}

<*
 D108: the FPS of the last frame (not averaged) and a graph of the last 120 frame times, top right. The graph's
 height is twice the target frame time (the cap, or the refresh rate with vsync or when unlimited); the line
 marks the target and frames over 1.5x the target are red (D364).
*>
fn void App.draw_fps(&self)
{
	if (!self.settings.show_fps) return;
	Ui* u = &self.ui;
	int n = (int)self.frame_ms.len;
	float last_ms = self.frame_ms[(self.frame_ms_pos + n - 1) % n];
	String text = last_ms > 0 ? string::tformat("%d fps", (int)math::round(1000 / last_ms)) : "- fps";
	float size = 15;
	float text_w = self.fonts.regular.measure("0000 fps", size);
	int bars = 120;
	float graph_w = (float)bars;
	float graph_h = 20;
	float h = 30;
	float w = 12 + text_w + 10 + graph_w + 12;
	gfx::Rect box = { self.r.view_w - w - 8, 8, w, h };
	self.r.rounded_rect(box, h / 2, u.theme.panel.with_alpha(0.9f));
	self.r.rounded_rect(box, h / 2, u.theme.border, 1);
	u.text_in(&self.fonts.regular, text, { box.x + 12, box.y, text_w, h }, size, u.theme.text, 1);
	// The frame time aimed at: the refresh period with vsync (the cap is off then), else the cap's.
	int target_fps = self.fps_cap > 0 && !self.settings.vsync ? self.fps_cap : self.win.refresh_rate();
	float target_ms = 1000.0f / (float)target_fps;
	float scale_ms = 2 * target_ms;
	gfx::Rect g = { box.x + 12 + text_w + 10, box.y + (h - graph_h) / 2, graph_w, graph_h };
	for (int i = 0; i < bars; i++)
	{
		float ms = self.frame_ms[(self.frame_ms_pos + n - bars + i) % n]; // oldest on the left
		if (ms <= 0) continue;
		float bh = math::min(1.0f, ms / scale_ms) * graph_h;
		Color c = ms > 1.5f * target_ms ? u.theme.bad : u.theme.accent2.with_alpha(0.8f);
		self.r.rect({ g.x + i, g.bottom() - bh, 1, bh }, c);
	}
	self.r.rect({ g.x, g.bottom() - graph_h / 2, graph_w, 1 }, u.theme.text_dim.with_alpha(0.5f));
}

