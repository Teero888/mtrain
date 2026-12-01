// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Thin wrapper around miniaudio (D21) so the C3 side never mirrors ma_device's large layout.
// One playback stream of interleaved float samples; mtrain fills it in the callback.
#include <stdlib.h>
#include <string.h>
#include "miniaudio.h"

typedef void (*MtAudioCallback)(void* user, float* out, unsigned int frames, unsigned int channels);

typedef struct MtAudio
{
	ma_context context;
	ma_device device;
	MtAudioCallback callback;
	void* user;
	char device_name[256];
} MtAudio;

static void data_callback(ma_device* device, void* output, const void* input, ma_uint32 frames)
{
	(void)input;
	MtAudio* a = (MtAudio*)device->pUserData;
	a->callback(a->user, (float*)output, frames, device->playback.channels);
}

// backend: 0 = miniaudio's default order, 1 = null (silent; tests), 2 = ALSA, 3 = PulseAudio, 4 = JACK, 5 = WASAPI,
// 6 = DirectSound (src/audio/audio.c3's Backend). A backend this platform lacks fails to open.
// periods: buffer size in periods (0 = miniaudio's default of 3).
MtAudio* mt_audio_open(unsigned int sample_rate, unsigned int period_frames, unsigned int periods, MtAudioCallback cb,
                       void* user, int backend)
{
	MtAudio* a = (MtAudio*)calloc(1, sizeof(MtAudio));
	if (!a) return 0;
	a->callback = cb;
	a->user = user;
	ma_backend chosen[1] = { ma_backend_null };
	switch (backend)
	{
		case 2: chosen[0] = ma_backend_alsa; break;
		case 3: chosen[0] = ma_backend_pulseaudio; break;
		case 4: chosen[0] = ma_backend_jack; break;
		case 5: chosen[0] = ma_backend_wasapi; break;
		case 6: chosen[0] = ma_backend_dsound; break;
		default: break;
	}
	ma_context_config ccfg = ma_context_config_init();
	if (ma_context_init(backend ? chosen : NULL, backend ? 1 : 0, &ccfg, &a->context) != MA_SUCCESS)
	{
		free(a);
		return 0;
	}
	ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
	cfg.playback.format = ma_format_f32;
	cfg.playback.channels = 2;
	cfg.sampleRate = sample_rate;
	cfg.periodSizeInFrames = period_frames;
	cfg.periods = periods;
	cfg.performanceProfile = ma_performance_profile_low_latency;
	// Without this AAudio keeps its default buffer (1536 frames, about 50 ms behind the keys on a test phone).
	cfg.aaudio.allowSetBufferCapacity = MA_TRUE;
	cfg.noPreSilencedOutputBuffer = MA_FALSE;
	cfg.dataCallback = data_callback;
	cfg.pUserData = a;
	if (ma_device_init(&a->context, &cfg, &a->device) != MA_SUCCESS)
	{
		ma_context_uninit(&a->context);
		free(a);
		return 0;
	}
	size_t len = 0;
	if (ma_device_get_name(&a->device, ma_device_type_playback, a->device_name, sizeof(a->device_name), &len) != MA_SUCCESS)
	{
		strcpy(a->device_name, "(unknown)");
	}
	return a;
}

int mt_audio_start(MtAudio* a) { return ma_device_start(&a->device) == MA_SUCCESS; }
void mt_audio_stop(MtAudio* a) { ma_device_stop(&a->device); }

void mt_audio_close(MtAudio* a)
{
	if (!a) return;
	ma_device_uninit(&a->device);
	ma_context_uninit(&a->context);
	free(a);
}

unsigned int mt_audio_sample_rate(MtAudio* a) { return a->device.sampleRate; }
unsigned int mt_audio_period_frames(MtAudio* a) { return a->device.playback.internalPeriodSizeInFrames; }
unsigned int mt_audio_periods(MtAudio* a) { return a->device.playback.internalPeriods; }
const char* mt_audio_backend_name(MtAudio* a) { return ma_get_backend_name(a->context.backend); }
const char* mt_audio_device_name(MtAudio* a) { return a->device_name; }
