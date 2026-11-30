// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::gfx::png, mtrain::store, mtrain::store::paths, mtrain::store::dirs, mtrain::ui, mtrain::app::debug, mtrain::midi, mtrain::audio, mtrain::i18n, mtrain::bind, mtrain::library, mtrain::play, mtrain::stats;
import std::io, std::math;

<* Command-line options (PV10). *>
struct Options
{
	String selftest;   // start on this screen; "" = hub
	String screenshot; // write a PNG of the last frame here
	int frames;        // exit after this many frames (0 = run until closed)
	int width, height;
	bool overlay;      // open the debug overlay at startup (debug builds)
	bool null_audio;   // use the silent audio device (default for --selftest, so tests make no sound)
	bool real_audio;   // force the real device even with --selftest
	String audio_backend; // --audio-backend default|alsa|pulse|jack
	String inspect;       // --inspect <file>: print an import summary and exit
	String browse;        // --browse <dir>: open the file browser there at startup (screenshots)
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
			case "--overlay": o.overlay = true;
			case "--null-audio": o.null_audio = true;
			case "--real-audio": o.real_audio = true;
			case "--audio-backend": if (has_next) o.audio_backend = args[++i];
			case "--inspect": if (has_next) o.inspect = args[++i];
			case "--browse": if (has_next) o.browse = args[++i];
			case "--audio-period": if (has_next) o.audio_period = args[++i].to_int() ?? 0;
			case "--audio-periods": if (has_next) o.audio_periods = args[++i].to_int() ?? 0;
			case "--audio-stress": o.audio_stress = true;
			case "--sheet": if (has_next) o.sheet = args[++i];
			case "--play": if (has_next) o.play = args[++i];
			case "--play-start": if (has_next) o.play_start = args[++i];
			case "--play-info": if (has_next) o.play_info = args[++i];
			case "--play-bar": o.play_bar = true;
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

<* The milestone-1 test screens (D60: every foundation works through a debug/test screen). *>
enum Screen : char (String name, String title)
{
	MENU { "menu", "Main menu" },     // D124/D174
	SONGS { "songs", "Song select" }, // D80/D122
	HUB { "hub", "Hub" },             // developer hub with the test screens (D124: debug builds)
	RENDERER_TEST { "renderer", "Renderer" },
	TEXT_TEST { "text", "Text & music font" },
	UI_TEST { "ui", "UI widgets" },
	MIDI_MONITOR { "midi", "MIDI monitor" },
	AUDIO_TEST { "audio", "Audio & metronome" },
	SETTINGS { "settings", "Settings & storage" },
	BINDINGS { "bindings", "Bindings" },
	LIBRARY { "library", "Library & import" },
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
	LibraryScreenState library_screen;
	SongSelect songs;       // milestone 2 step 6
	SightScreen sight;      // D295
	ProfileMenu profiles;   // D312/D314: the main menu's profile dropdown
	Screen last_screen;     // the screen of the previous frame
	FileBrowser browser;    // D87 in-app file browser (modal)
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
	ScreenAwake awake;       // D268: the monitor stays on while the piano is in use
	double[2] awake_pos;     // the playheads (run, song select's preview) at the last frame
	Screen screen;
	int frame;
	double last_time;
	float dt;
	// Display settings (will move into settings storage, step f).
	int fps_cap;          // 0 = uncapped
	float ui_scale_mult;  // D61 manual multiplier on top of the monitor content scale
	// Debug overlay
	bool overlay_open;
	bool show_imgui_demo;
	float[240] frame_ms;
	int frame_ms_pos;
	// MIDI (step d)
	Midi* midi;             // null if the sequencer could not be opened
	MidiLog midi_log;
	// Audio (step e)
	Audio* audio;           // null if no output device could be opened
	AudioTestState audio_test;
	// UI test screen state
	bool test_toggle;
	float test_slider;
	DString test_text;
	int test_selected;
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
	self.library_screen.init();
	self.songs.init();
	self.browser.init();
	self.languages = i18n::languages(self.resource_dir);
	self.win = gfx::create("mtrain", self.opt.width, self.opt.height)!;
	self.awake.init();
	self.r.init()!;
	self.fonts.load()!;
	self.ui.init(&self.r, &self.fonts.regular, &self.fonts.semibold, &self.fonts.bold);
	self.ui.clipboard_window = self.win;
	self.apply_language();
	self.bindings.context = MENU; // D100: no play modes yet, so menus are always active
	debug::init(self.win);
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
		String sf = self.settings.soundfont == "auto" ? audio::default_soundfont() : self.settings.soundfont;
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
	self.overlay_open = self.opt.overlay && debug::AVAILABLE;
	self.test_slider = 0.5f;
	self.test_text.init(mem);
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
			self.sight.ready_until = 0; // the first prompt at once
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
	self.last_time = gfx::time();
}

fn void App.destroy(&self)
{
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
	self.sheet_test.free();
	self.play_log_practice(); // D222: a run going on when mtrain closes
	self.play_screen.free();
	// Settings changed through hot keys or screens (F11, MIDI sources, ...) persist across runs.
	if (catch err = self.settings.save(self.config_dir, self.profile_dir)) io::eprintfn("saving settings failed: %s", err);
	if (catch err = self.bindings.save(self.config_dir)) io::eprintfn("saving bindings failed: %s", err);
	self.bindings.free();
	self.library_screen.free();
	self.songs.free();
	self.library.free();
	self.sight.free();
	self.profiles.free();
	self.history.free();
	self.calib.errs.free();
	i18n::free_languages(self.languages);
	i18n::unload();
	self.test_text.free();
	if (self.settings_screen.color_text_init)
	{
		foreach (&d : self.settings_screen.color_text) d.free();
	}
	if (self.settings_screen.status.ptr) free(self.settings_screen.status);
	self.keyboards.free();
	free_openers();
	debug::shutdown();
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

fn float App.scale(&self) => self.win.content_scale * self.ui_scale_mult;

fn void App.main_loop(&self)
{
	while (!self.win.should_close())
	{
		self.win.poll();
		double now = gfx::time();
		self.dt = (float)math::clamp(now - self.last_time, 0.0, 0.25);
		self.last_time = now;
		self.frame_ms[self.frame_ms_pos] = self.dt * 1000;
		self.frame_ms_pos = (self.frame_ms_pos + 1) % (int)self.frame_ms.len;

		self.handle_global_keys();
		self.update_midi();
		if (self.opt.audio_stress) self.audio_stress_step(now);
		self.run_actions();
		self.reap_openers(); // D189: folder openers that have finished
		self.handle_dropped_files();
		self.ui.input_blocked = debug::wants_mouse() || debug::wants_keyboard();
		float scale = self.scale();
		self.ui.feed_events(self.win.events.array_view(), scale, (float)self.win.mouse_x, (float)self.win.mouse_y);

		bool last;
		// Everything allocated with the temp allocator during a frame is released at its end.
		@pool()
		{
			self.r.begin_frame(self.win.fb_w, self.win.fb_h, scale, self.ui.theme.bg_bottom);
			self.ui.begin_frame(now, self.dt);
			self.draw_screen();
			self.draw_fps();
			self.ui.end_frame();
			self.frame++;
			last = self.opt.frames > 0 && self.frame >= self.opt.frames;
			self.r.end_frame();
			self.draw_overlay();
			if (last && self.opt.screenshot.len > 0) self.write_screenshot();
			// Self-tests: content sticking out of a panel is a layout bug (scripts/selftest.sh fails on this line).
			if (last && self.ui.overflows > 0) io::eprintfn("layout: content overflows %d panel(s)", self.ui.overflows);
		};
		self.keep_screen_awake(now);
		self.win.swap();
		if (last) break;
		self.limiter.wait();
	}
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
		if (self.ui.search_active && !debug::wants_keyboard() && self.ui.search_feed(ev))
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
		if (self.screen == SONGS && !self.browser.is_open && !debug::wants_keyboard() && ev.action != (int)gfx::RELEASE &&
		    !ui::types_text(ev.key, ev.mods) && self.bindings.key_matches(PAUSE_BACK, ev.key, ev.mods))
		{
			ev.consumed = true;
			self.bindings.handle_key(ev.key, ev.action, ev.mods);
			continue;
		}
		// Keys type into a focused text field instead; the file browser handles its own keys (D91). Releases always
		// reach the bindings (an action held down, D234, must not stay held).
		if (ev.action != (int)gfx::RELEASE && (self.ui.focus != 0 || self.browser.is_open || debug::wants_keyboard())) continue;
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
			case TOGGLE_DEBUG_OVERLAY: // D58: debug overlay (debug builds)
				if (debug::AVAILABLE) self.overlay_open = !self.overlay_open;
			case SHEET_ZOOM_IN: self.settings.sheet_zoom = math::min(3.0f, self.settings.sheet_zoom * 1.1f);
			case SHEET_ZOOM_OUT: self.settings.sheet_zoom = math::max(0.4f, self.settings.sheet_zoom / 1.1f);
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
					// Back where it came from; on the hub the keyboard focus is on the screen we left.
					Screen to = self.screen.back();
					self.ui.nav_focus = self.ui.id(to == HUB ? self.screen.label() : "");
					self.screen = to;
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
		case HUB: self.draw_hub();
		case RENDERER_TEST: draw_renderer_test(&self.r);
		case TEXT_TEST: draw_text_test(&self.r, &self.fonts);
		case UI_TEST: self.draw_ui_test();
		case MIDI_MONITOR: self.draw_midi_monitor();
		case AUDIO_TEST: self.draw_audio_test();
		case SETTINGS: self.draw_settings();
		case BINDINGS: self.draw_bindings();
		case LIBRARY: self.draw_library();
		case SHEET_TEST: self.draw_sheet_test();
		case PLAY: self.draw_play();
		case HISTORY: self.draw_history();
		case CALIBRATE: self.draw_calibrate();
		case SIGHT: self.draw_sight();
	}
	// D240: in song select the setup's play actions stay available (D214's rule: the menu wins a shared trigger).
	if (self.screen != PLAY && !(self.screen == SIGHT && self.sight.running())) self.set_binding_context(MENU, self.screen == SONGS);
	if (self.screen != HUB && self.screen != PLAY && self.screen != MENU) // on the play screen Esc pauses
	{
		self.r.text(&self.fonts.regular, i18n::tr("common.back_hint"), self.r.view_w - 170, self.r.view_h - 30, 15,
		            self.ui.theme.text_dim);
	}
	if (modal)
	{
		self.ui.resume_input(saved);
		self.draw_file_browser();
	}
}

fn void App.draw_hub(&self)
{
	Ui* u = &self.ui;
	u.background();
	float w = math::min(self.r.view_w - 80, 760.0f);
	gfx::Rect area = { (self.r.view_w - w) / 2, 60, w, self.r.view_h - 120 };
	u.push_layout(area);
	u.heading(i18n::tr("hub.title"), 56);
	u.label(i18n::tr("hub.subtitle"), u.theme.text_dim);
	u.space(16);
	foreach (s : Screen::values)
	{
		if (s == HUB || s == PLAY || s == MENU || s == SONGS || s == HISTORY || s == CALIBRATE || s == SIGHT) continue; // reached from their own places
		if (u.button(s.label())) self.screen = s;
	}
	u.space(16);
	u.label(i18n::tr(debug::AVAILABLE ? "hub.keys" : "hub.keys_release"), u.theme.text_dim, 15);
	u.pop_layout();
}

fn void App.draw_ui_test(&self)
{
	Ui* u = &self.ui;
	u.background();
	float w = math::min(self.r.view_w - 80, 1100.0f);
	float x = (self.r.view_w - w) / 2;
	float col_w = (w - 24) / 2;
	float h = self.r.view_h - 100;

	u.begin_panel({ x, 40, col_w, h }, "Widgets");
	u.begin_row(u.theme.widget_h);
	if (u.button("Primary", 0, true)) io::printn("primary clicked");
	if (u.button("Secondary")) io::printn("secondary clicked");
	u.end_row();
	u.toggle("Metronome", &self.test_toggle);
	u.slider("Tempo", &self.test_slider, 0.4f, 1.0f, "%.2f");
	u.text_input("Search##test", &self.test_text, "Search pieces...");
	@pool()
	{
		u.label(string::tformat("toggle=%s  slider=%.2f  text=\"%s\"", self.test_toggle, self.test_slider,
		        self.test_text.str_view()), u.theme.text_dim, 15);
	};
	u.end_panel();

	gfx::Rect list_panel = { x + col_w + 24, 40, col_w, h };
	u.begin_panel(list_panel, "Scrolling list");
	gfx::Rect list_rect = u.next_rect(0, u.fill_h());
	u.begin_scroll("pieces", list_rect);
	for (int i = 0; i < 40; i++)
	{
		@pool()
		{
			if (u.selectable(string::tformat("Piece %d##p%d", i + 1, i), self.test_selected == i)) self.test_selected = i;
		};
	}
	u.end_scroll(list_rect);
	u.end_panel();
}

<*
 D108: the FPS of the last frame (not averaged) and a graph of the last 120 frame times, top right. The graph's
 height is twice the target frame time (the cap, or the refresh rate when unlimited); the line marks the
 target and frames over 1.5x the target are red.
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
	float target_ms = 1000.0f / (float)(self.fps_cap > 0 ? self.fps_cap : self.win.refresh_rate());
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

fn void App.draw_overlay(&self)
{
	if (!debug::AVAILABLE || !self.overlay_open) return;
	debug::begin_frame();
	if (debug::begin("mtrain debug"))
	{
		@pool()
		{
			float avg = 0;
			foreach (v : self.frame_ms) avg += v;
			avg /= self.frame_ms.len;
			debug::text(string::tformat("%.1f fps  (%.2f ms avg)", avg > 0 ? 1000 / avg : 0, avg));
			debug::plot("##frametimes", &self.frame_ms, self.frame_ms_pos, 0, 20, 260, 60);
			debug::text(string::tformat("draw calls %d   quads %d", self.r.draw_calls, self.r.quads));
			debug::text(string::tformat("framebuffer %dx%d   scale %.2f", self.win.fb_w, self.win.fb_h, self.scale()));
			debug::text(string::tformat("monitor refresh %d Hz", self.win.refresh_rate()));
			debug::separator();
			if (debug::slider_int("FPS cap (0 = off)", &self.fps_cap, 0, 1000))
			{
				self.settings.fps_cap = self.fps_cap;
				self.apply_display_settings();
			}
			if (debug::slider_float("UI scale", &self.ui_scale_mult, 0.5f, 2.0f)) self.settings.ui_scale = self.ui_scale_mult;
			bool borderless = self.win.borderless;
			if (debug::checkbox("Borderless fullscreen", &borderless))
			{
				self.win.set_borderless(borderless);
				self.settings.window_mode = borderless ? BORDERLESS : WINDOWED;
			}
			debug::checkbox("ImGui demo window", &self.show_imgui_demo);
		};
	}
	debug::end();
	if (self.show_imgui_demo) debug::demo_window(&self.show_imgui_demo);
	debug::end_frame();
}

<* Visual test for step (a): gradients, rounded rects, outlines, circles, lines, clipping. *>
fn void draw_renderer_test(Renderer* r)
{
	float w = r.view_w;
	float h = r.view_h;
	r.rect_gradient({ 0, 0, w, h }, gfx::rgba(40, 30, 70), gfx::rgba(12, 12, 20));
	r.rect({ 40, 40, 200, 120 }, gfx::rgba(230, 70, 90));
	r.rounded_rect({ 280, 40, 200, 120 }, 24, gfx::rgba(255, 102, 170));
	r.rounded_rect({ 520, 40, 200, 120 }, 24, gfx::rgba(120, 200, 255), 4);
	r.circle(860, 100, 60, gfx::rgba(255, 220, 90));
	r.circle(1020, 100, 60, gfx::rgba(255, 255, 255), 6);
	for (int i = 0; i < 12; i++)
	{
		float a = i * (float)math::PI / 12;
		r.line(160, 340, 160 + math::cos(a) * 120, 340 + math::sin(a) * 120, 3, gfx::rgba(255, 255, 255, 200));
	}
	r.rect({ 400, 220, 300, 240 }, gfx::rgba(255, 255, 255, 30));
	r.push_clip({ 400, 220, 300, 240 });
	r.circle(550, 340, 180, gfx::rgba(80, 220, 140));
	r.pop_clip();
	r.rounded_rect({ 760, 240, 260, 160 }, 16, gfx::rgba(255, 102, 170, 160));
	r.rounded_rect({ 840, 300, 260, 160 }, 16, gfx::rgba(120, 200, 255, 160));
	for (int i = 0; i < 6; i++)
	{
		r.rounded_rect({ 40 + i * 190.0f, 560, 170, 44 }, 22, gfx::rgba(60, 60, 90).mix(gfx::rgba(255, 102, 170), i / 5.0f));
	}
}
