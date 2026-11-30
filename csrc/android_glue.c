// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Small Android services for src/gfx/platform.c3 that need Java: opening the system file picker
// (MtrainActivity.pickFiles) and receiving the files it copied into the app's cache (nativeFilesPicked). Also sends
// mtrain's stdout and stderr to the system log (adb logcat -s mtrain), where they would otherwise be lost.
#ifdef __ANDROID__
#include <jni.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <android/log.h>
#include <SDL3/SDL_system.h>

static int log_pipe[2];

static void* log_thread(void* arg)
{
	(void)arg;
	char buf[1024];
	size_t len = 0;
	for (;;)
	{
		ssize_t n = read(log_pipe[0], buf + len, sizeof(buf) - 1 - len);
		if (n <= 0) break;
		len += (size_t)n;
		// One log line per text line; a line longer than the buffer goes out in pieces.
		char* start = buf;
		char* nl;
		while ((nl = memchr(start, '\n', len - (size_t)(start - buf))))
		{
			*nl = 0;
			__android_log_write(ANDROID_LOG_INFO, "mtrain", start);
			start = nl + 1;
		}
		len -= (size_t)(start - buf);
		memmove(buf, start, len);
		if (len == sizeof(buf) - 1)
		{
			buf[len] = 0;
			__android_log_write(ANDROID_LOG_INFO, "mtrain", buf);
			len = 0;
		}
	}
	return NULL;
}

__attribute__((constructor)) static void redirect_output(void)
{
	if (pipe(log_pipe) != 0) return;
	setvbuf(stdout, NULL, _IOLBF, 0);
	setvbuf(stderr, NULL, _IONBF, 0);
	dup2(log_pipe[1], STDOUT_FILENO);
	dup2(log_pipe[1], STDERR_FILENO);
	pthread_t t;
	if (pthread_create(&t, NULL, log_thread, NULL) == 0) pthread_detach(t);
}

#define MT_PICKED_MAX 256

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static char* picked[MT_PICKED_MAX];
static int picked_count;

// Calls a no-argument void method of the activity; 0 on success.
static int call_activity(const char* method)
{
	JNIEnv* env = (JNIEnv*)SDL_GetAndroidJNIEnv();
	jobject activity = (jobject)SDL_GetAndroidActivity();
	if (!env || !activity) return -1;
	jclass cls = (*env)->GetObjectClass(env, activity);
	jmethodID m = (*env)->GetMethodID(env, cls, method, "()V");
	int err = 0;
	if (m)
	{
		(*env)->CallVoidMethod(env, activity, m);
	}
	else
	{
		err = -1;
	}
	if ((*env)->ExceptionCheck(env))
	{
		(*env)->ExceptionClear(env);
		err = -1;
	}
	(*env)->DeleteLocalRef(env, cls);
	(*env)->DeleteLocalRef(env, activity);
	return err;
}

// Opens the system's file picker; the chosen files arrive later through mt_android_take_picked.
int mt_android_pick_files(void) { return call_activity("pickFiles"); }

// Called by MtrainActivity (on a worker thread) with the paths of the files it copied.
JNIEXPORT void JNICALL Java_io_github_teero888_mtrain_MtrainActivity_nativeFilesPicked(JNIEnv* env, jclass cls,
                                                                                       jobjectArray paths)
{
	jsize n = (*env)->GetArrayLength(env, paths);
	pthread_mutex_lock(&lock);
	for (jsize i = 0; i < n && picked_count < MT_PICKED_MAX; i++)
	{
		jstring s = (jstring)(*env)->GetObjectArrayElement(env, paths, i);
		const char* c = (*env)->GetStringUTFChars(env, s, NULL);
		if (c)
		{
			picked[picked_count++] = strdup(c);
			(*env)->ReleaseStringUTFChars(env, s, c);
		}
		(*env)->DeleteLocalRef(env, s);
	}
	pthread_mutex_unlock(&lock);
}

// The next picked file's path (malloc'ed, the caller frees it), or NULL.
char* mt_android_take_picked(void)
{
	char* p = NULL;
	pthread_mutex_lock(&lock);
	if (picked_count > 0)
	{
		p = picked[0];
		memmove(picked, picked + 1, (size_t)(picked_count - 1) * sizeof(char*));
		picked_count--;
	}
	pthread_mutex_unlock(&lock);
	return p;
}
#endif
