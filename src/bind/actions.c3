// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Every bindable action (D16) with its config name and default keyboard binding (D58, D86). *>
module mtrain::bind;

<* Where an action works (D100): menu navigation and play-mode keys may share keys; global ones work everywhere. *>
enum Context : char
{
	GLOBAL,
	MENU, // menu screens, panels and dialogs
	PLAY, // while playing
}

enum Action : char (String name, String default_keys, Context context)
{
	// Global
	PAUSE_BACK { "pause_back", "key:Escape", GLOBAL },
	TOGGLE_DEBUG_OVERLAY { "debug_overlay", "key:F12", GLOBAL },
	TOGGLE_FULLSCREEN { "fullscreen", "key:F11", GLOBAL },
	TOGGLE_FPS { "show_fps", "key:Ctrl+Shift+F", GLOBAL }, // D109
	SHEET_ZOOM_IN { "sheet_zoom_in", "key:Ctrl+Equal", GLOBAL },   // D138
	SHEET_ZOOM_OUT { "sheet_zoom_out", "key:Ctrl+Minus", GLOBAL },
	// Menu navigation (D98, D99): arrows, vim h/j/k/l, Emacs Ctrl+B/N/P/F
	NAV_UP { "nav_up", "key:Up, key:K, key:Ctrl+P", MENU },
	NAV_DOWN { "nav_down", "key:Down, key:J, key:Ctrl+N", MENU },
	NAV_LEFT { "nav_left", "key:Left, key:H, key:Ctrl+B", MENU },
	NAV_RIGHT { "nav_right", "key:Right, key:L, key:Ctrl+F", MENU },
	NAV_NEXT { "nav_next", "key:Tab", MENU },
	NAV_PREV { "nav_prev", "key:Shift+Tab", MENU },
	NAV_CONFIRM { "nav_confirm", "key:Enter, key:KeypadEnter, key:Space", MENU },
	SEARCH_FORWARD { "search_forward", "key:Ctrl+S", MENU },   // D104
	SEARCH_BACKWARD { "search_backward", "key:Ctrl+R", MENU },
	// Playing (D58)
	PLAY_PAUSE { "play_pause", "key:Space", PLAY },
	RESTART { "restart", "key:R", PLAY },
	PREV_SEGMENT { "prev_segment", "key:Left", PLAY },
	NEXT_SEGMENT { "next_segment", "key:Right", PLAY },
	TEMPO_UP { "tempo_up", "key:Up", PLAY },
	TEMPO_DOWN { "tempo_down", "key:Down", PLAY },
	CYCLE_HANDS { "cycle_hands", "key:H", PLAY },
	LOOP_TOGGLE { "loop_toggle", "key:L", PLAY },
	METRONOME_TOGGLE { "metronome_toggle", "key:M", PLAY },
	CONTROL_BAR { "control_bar", "key:Enter, key:KeypadEnter", PLAY }, // D212
	// Segments (D70, D86)
	JUMP_SEGMENT_1 { "jump_segment_1", "key:1", PLAY },
	JUMP_SEGMENT_2 { "jump_segment_2", "key:2", PLAY },
	JUMP_SEGMENT_3 { "jump_segment_3", "key:3", PLAY },
	JUMP_SEGMENT_4 { "jump_segment_4", "key:4", PLAY },
	JUMP_SEGMENT_5 { "jump_segment_5", "key:5", PLAY },
	JUMP_SEGMENT_6 { "jump_segment_6", "key:6", PLAY },
	JUMP_SEGMENT_7 { "jump_segment_7", "key:7", PLAY },
	JUMP_SEGMENT_8 { "jump_segment_8", "key:8", PLAY },
	JUMP_SEGMENT_9 { "jump_segment_9", "key:9", PLAY },
	SET_SEGMENT_START { "set_segment_start", "key:LeftBracket", PLAY },
	SET_SEGMENT_END { "set_segment_end", "key:RightBracket", PLAY },
	PREV_BAR { "prev_bar", "key:Shift+Left", PLAY },
	NEXT_BAR { "next_bar", "key:Shift+Right", PLAY },
	SAVE_LOOP_AS_SEGMENT { "save_loop_as_segment", "key:S", PLAY },
}

<* True if actions of these contexts can be active at the same time (so a shared trigger is a conflict). *>
fn bool Context.overlaps(self, Context o) => self == GLOBAL || o == GLOBAL || self == o;

<* i18n key for the action's display name. *>
fn String Action.label_key(self) => string::tformat("action.%s", self.name);
