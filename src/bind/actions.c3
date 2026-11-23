// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Every bindable action (D16) with its config name and default keyboard binding (D58, D86). *>
module mtrain::bind;

enum Action : char (String name, String default_keys)
{
	// Global
	PAUSE_BACK { "pause_back", "key:Escape" },
	TOGGLE_DEBUG_OVERLAY { "debug_overlay", "key:F12" },
	TOGGLE_FULLSCREEN { "fullscreen", "key:F11" },
	// Playing (D58)
	PLAY_PAUSE { "play_pause", "key:Space" },
	RESTART { "restart", "key:R" },
	PREV_SEGMENT { "prev_segment", "key:Left" },
	NEXT_SEGMENT { "next_segment", "key:Right" },
	TEMPO_UP { "tempo_up", "key:Up" },
	TEMPO_DOWN { "tempo_down", "key:Down" },
	SWITCH_VIEW { "switch_view", "key:Tab" },
	CYCLE_HANDS { "cycle_hands", "key:H" },
	LOOP_TOGGLE { "loop_toggle", "key:L" },
	METRONOME_TOGGLE { "metronome_toggle", "key:M" },
	// Segments (D70, D86)
	JUMP_SEGMENT_1 { "jump_segment_1", "key:1" },
	JUMP_SEGMENT_2 { "jump_segment_2", "key:2" },
	JUMP_SEGMENT_3 { "jump_segment_3", "key:3" },
	JUMP_SEGMENT_4 { "jump_segment_4", "key:4" },
	JUMP_SEGMENT_5 { "jump_segment_5", "key:5" },
	JUMP_SEGMENT_6 { "jump_segment_6", "key:6" },
	JUMP_SEGMENT_7 { "jump_segment_7", "key:7" },
	JUMP_SEGMENT_8 { "jump_segment_8", "key:8" },
	JUMP_SEGMENT_9 { "jump_segment_9", "key:9" },
	SET_SEGMENT_START { "set_segment_start", "key:LeftBracket" },
	SET_SEGMENT_END { "set_segment_end", "key:RightBracket" },
	PREV_BAR { "prev_bar", "key:Shift+Left" },
	NEXT_BAR { "next_bar", "key:Shift+Right" },
	SAVE_LOOP_AS_SEGMENT { "save_loop_as_segment", "key:S" },
}

<* i18n key for the action's display name. *>
fn String Action.label_key(self) => string::tformat("action.%s", self.name);
