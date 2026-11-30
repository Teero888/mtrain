// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Android MIDI glue (D325). The Java side (android/java/.../MidiBridge.java) finds MIDI devices through MidiManager,
// opens them and hands each opened MidiDevice to nativeDeviceAdded; here it becomes an AMidiDevice in a slot.
// src/midi/android.c3 reads the slots' output ports on its own thread through the small mt_amidi_* API below.
#ifdef __ANDROID__
#include <jni.h>
#include <amidi/AMidi.h>
#include <pthread.h>
#include <string.h>
#include <stdint.h>

#define MT_SLOTS 32
#define MT_PORTS 16

typedef struct
{
	int used;
	AMidiDevice* device;
	char name[128];
	int outs, ins; // the device's output ports (it sends, we read) and input ports (we send)
	AMidiOutputPort* open[MT_PORTS];
	AMidiInputPort* send_port; // input port 0, if the device has one
} MtSlot;

static MtSlot slots[MT_SLOTS];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static volatile int version; // bumped on every device change

static void close_slot(MtSlot* s)
{
	for (int p = 0; p < MT_PORTS; p++)
	{
		if (s->open[p]) AMidiOutputPort_close(s->open[p]);
		s->open[p] = NULL;
	}
	if (s->send_port) AMidiInputPort_close(s->send_port);
	s->send_port = NULL;
	if (s->device) AMidiDevice_release(s->device);
	s->device = NULL;
	s->used = 0;
}

// Called by MidiBridge on the main thread once a device is open; returns false if it couldn't be taken.
JNIEXPORT jboolean JNICALL Java_io_github_teero888_mtrain_MidiBridge_nativeDeviceAdded(JNIEnv* env, jclass cls,
                                                                                       jint slot, jobject device,
                                                                                       jstring name)
{
	if (slot < 0 || slot >= MT_SLOTS) return JNI_FALSE;
	AMidiDevice* dev = NULL;
	if (AMidiDevice_fromJava(env, device, &dev) != AMEDIA_OK || !dev) return JNI_FALSE;
	pthread_mutex_lock(&lock);
	MtSlot* s = &slots[slot];
	if (s->used) close_slot(s);
	memset(s, 0, sizeof(*s));
	s->used = 1;
	s->device = dev;
	const char* n = (*env)->GetStringUTFChars(env, name, NULL);
	if (n)
	{
		strncpy(s->name, n, sizeof(s->name) - 1);
		(*env)->ReleaseStringUTFChars(env, name, n);
	}
	ssize_t outs = AMidiDevice_getNumOutputPorts(dev);
	ssize_t ins = AMidiDevice_getNumInputPorts(dev);
	s->outs = outs < 0 ? 0 : (outs > MT_PORTS ? MT_PORTS : (int)outs);
	s->ins = ins < 0 ? 0 : (int)ins;
	if (s->ins > 0) AMidiInputPort_open(dev, 0, &s->send_port);
	version++;
	pthread_mutex_unlock(&lock);
	return JNI_TRUE;
}

JNIEXPORT void JNICALL Java_io_github_teero888_mtrain_MidiBridge_nativeDeviceRemoved(JNIEnv* env, jclass cls, jint slot)
{
	if (slot < 0 || slot >= MT_SLOTS) return;
	pthread_mutex_lock(&lock);
	if (slots[slot].used) close_slot(&slots[slot]);
	version++;
	pthread_mutex_unlock(&lock);
}

int mt_amidi_version(void) { return version; }

// 1 and the device's name and port counts if the slot holds a device, else 0.
int mt_amidi_device(int slot, char* name, int cap, int* outs, int* ins)
{
	if (slot < 0 || slot >= MT_SLOTS) return 0;
	pthread_mutex_lock(&lock);
	MtSlot* s = &slots[slot];
	int used = s->used;
	if (used)
	{
		strncpy(name, s->name, (size_t)cap - 1);
		name[cap - 1] = 0;
		*outs = s->outs;
		*ins = s->ins;
	}
	pthread_mutex_unlock(&lock);
	return used;
}

// Opens (on = 1) or closes one of the device's output ports for reading; 0 on success.
int mt_amidi_set_open(int slot, int port, int on)
{
	if (slot < 0 || slot >= MT_SLOTS || port < 0 || port >= MT_PORTS) return -1;
	int err = 0;
	pthread_mutex_lock(&lock);
	MtSlot* s = &slots[slot];
	if (!s->used || port >= s->outs)
	{
		err = -1;
	}
	else if (on && !s->open[port])
	{
		if (AMidiOutputPort_open(s->device, port, &s->open[port]) != AMEDIA_OK)
		{
			s->open[port] = NULL;
			err = -1;
		}
	}
	else if (!on && s->open[port])
	{
		AMidiOutputPort_close(s->open[port]);
		s->open[port] = NULL;
	}
	pthread_mutex_unlock(&lock);
	return err;
}

// The next message from an open port: its byte count (0 if none is waiting, -1 if the port isn't open).
// time_ns: System.nanoTime(), which is CLOCK_MONOTONIC.
int mt_amidi_receive(int slot, int port, uint8_t* buf, int cap, int64_t* time_ns)
{
	if (slot < 0 || slot >= MT_SLOTS || port < 0 || port >= MT_PORTS) return -1;
	int n = -1;
	pthread_mutex_lock(&lock);
	MtSlot* s = &slots[slot];
	if (s->used && s->open[port])
	{
		int32_t opcode = 0;
		size_t got = 0;
		n = 0;
		for (;;)
		{
			ssize_t r = AMidiOutputPort_receive(s->open[port], &opcode, buf, (size_t)cap, &got, time_ns);
			if (r <= 0) break;
			if (opcode == AMIDI_OPCODE_DATA)
			{
				n = (int)got;
				break;
			}
		}
	}
	pthread_mutex_unlock(&lock);
	return n;
}

// Sends bytes to every device that can receive (its input port 0).
void mt_amidi_send(const uint8_t* bytes, int len)
{
	pthread_mutex_lock(&lock);
	for (int i = 0; i < MT_SLOTS; i++)
	{
		if (slots[i].used && slots[i].send_port) AMidiInputPort_send(slots[i].send_port, bytes, (size_t)len);
	}
	pthread_mutex_unlock(&lock);
}
#endif
