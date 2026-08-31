//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// ===========================================================================
// Command implementations of the Rebol/Speak extension.
//
// One function per command; the enum, the declarations, the dispatch table
// and the `_init` handler are all generated from speak.reb.
//

#include "gen-speak.h"
#include "speak.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef TO_WINDOWS
#include <windows.h>
#endif

// A handle argument is only usable when it is of the registered type AND its
// context is still alive (it may have been released with `release`).
#define ARG_Is_Voice(n)    (FRM_IS_HANDLE(n, Handle_VoiceHandle) && IS_USED_HOB(RXA_HANDLE_CONTEXT(frm, n)))
#define ARG_Is_Integer(n)  (RXA_TYPE(frm, n) == RXT_INTEGER)

static const REBYTE* ERR_INVALID_HANDLE = (const REBYTE*)"Invalid voice handle!";
static const REBYTE* ERR_NO_HANDLE      = (const REBYTE*)"Failed to create the voice handle!";
static const REBYTE* ERR_NO_MEMORY      = (const REBYTE*)"Not enough memory for the text to be spoken!";
static const REBYTE* ERR_NO_VOICE       = (const REBYTE*)"Failed to create the system speech synthesizer!";


// Turns a C string into a Rebol string series. The extension interface uses
// UTF-8 throughout, but the names coming from the system may hold anything,
// so they go through the host's decoder rather than a plain copy.
static REBSER* utf8_to_string(const char *utf8) {
	if (utf8 == NULL) return NULL;
	return RL_DECODE_UTF_STRING((REBYTE*)utf8, (REBCNT)strlen(utf8), 8, FALSE, FALSE);
}

// A fresh handle context is zeroed, which for the volume would mean silence.
// No synthesizer is created here - that waits until something is spoken.
static REBHOB* make_voice(void) {
	REBHOB *hob = RL_MAKE_HANDLE_CONTEXT(Handle_VoiceHandle);
	if (hob) ((voice_t*)hob->data)->volume = 1.0;
	return hob;
}


//== commands =================================================================

COMMAND cmd_speak_voices(RXIFRM *frm, void *ctx) {
	int     count = voice_count();
	int     i, n = 0;
	REBSER *blk;

	blk = (REBSER*)RL_MAKE_BLOCK(count > 0 ? count : 1);
	if (blk == NULL) RETURN_ERROR(ERR_NO_MEMORY);

	// Nothing references the block yet, so a recycle triggered by the string
	// allocations below could take it - and every name already stored in it.
	RL_PROTECT_GC(blk, 1);

	for (i = 1; i <= count; i++) {
		char   *name = voice_name(i);
		REBSER *str  = utf8_to_string(name);
		RXIARG  val;

		if (name) free(name);
		if (str == NULL) continue;

		CLEAR(&val, sizeof(val));
		val.series = str;
		val.index  = 0;
		RL_SET_VALUE(blk, n++, val, RXT_STRING);
	}

	RL_PROTECT_GC(blk, 0);

	RXA_SERIES(frm, 1) = blk;
	RXA_INDEX(frm, 1)  = 0;
	RXA_TYPE(frm, 1)   = RXT_BLOCK;
	return RXR_VALUE;
}

COMMAND cmd_speak_make_voice(RXIFRM *frm, void *ctx) {
	// Read the arguments before RETURN_HANDLE writes over the first one.
	int      with_number = RXA_REF(frm, 1);
	int      number      = with_number ? RXA_INT32(frm, 2) : 0;
	REBHOB  *hob         = make_voice();

	if (hob == NULL) RETURN_ERROR(ERR_NO_HANDLE);
	if (with_number) voice_set_number((voice_t*)hob->data, number);
	RETURN_HANDLE(hob);
}

COMMAND cmd_speak_say(RXIFRM *frm, void *ctx) {
	REBSER  *ser   = RXA_SERIES(frm, 1);
	REBLEN   index = RXA_INDEX(frm, 1);
	REBLEN   tail  = SERIES_TAIL(ser);
	REBLEN   len;
	REBHOB  *hob;
	voice_t *voice;
	int no_wait = RXA_REF(frm, 4);

	if (index > tail) index = tail;
	len = tail - index;

	// `/as` carries either an existing voice handle, which is reused (and
	// returned again), or a system voice number for a fresh one.
	if (ARG_Is_Voice(3)) {
		hob = RXA_HANDLE_CONTEXT(frm, 3);
		voice = (voice_t*)hob->data;
	} else {
		// Also the path taken when the handle given is no longer alive -
		// the caller gets a working one back instead of an error.
		hob = make_voice();
		if (hob == NULL) RETURN_ERROR(ERR_NO_HANDLE);
		voice = (voice_t*)hob->data;
	}

	if (ARG_Is_Integer(3)) voice_set_number(voice, RXA_INT32(frm, 3));

	// Strings now always cross the extension interface as UTF-8 bytes, so
	// the text is simply copied out of the series into a buffer owned by
	// the handle - the series itself may be moved or collected while an
	// asynchronous (/no-wait) speech is still running.
#ifdef TO_WINDOWS
	{
		// The Windows API wants a wide string. A UTF-8 sequence never
		// expands, so `len` code units is always enough room.
		int wlen;
		REBUNI *uni = (REBUNI*)realloc(voice->text, (len + 1) * sizeof(REBUNI));
		if (uni == NULL) RETURN_ERROR(ERR_NO_MEMORY);
		voice->text = uni;
		wlen = len > 0
			? MultiByteToWideChar(CP_UTF8, 0, (LPCCH)(SERIES_DATA(ser) + index), (int)len, (LPWSTR)uni, (int)len)
			: 0;
		if (wlen < 0) wlen = 0;
		uni[wlen] = 0;
	}
#else
	{
		char *utf8 = (char*)realloc(voice->text, len + 1);
		if (utf8 == NULL) RETURN_ERROR(ERR_NO_MEMORY);
		if (len > 0) memcpy(utf8, SERIES_DATA(ser) + index, len);
		utf8[len] = 0;
		voice->text = utf8;
	}
#endif

	// A machine with no working speech API used to be indistinguishable
	// from a successful call - it returned a handle just the same.
	if (speak(voice, no_wait) != 0) RETURN_ERROR(ERR_NO_VOICE);

	RETURN_HANDLE(hob);
}

COMMAND cmd_speak_stop(RXIFRM *frm, void *ctx) {
	if (!ARG_Is_Voice(1)) RETURN_ERROR(ERR_INVALID_HANDLE);
	stop_voice((voice_t*)RXA_HANDLE_CONTEXT(frm, 1)->data);
	return RXR_UNSET;
}


//== handle callbacks =========================================================

int VoiceHandle_free(void *hndl) {
	REBHOB  *hob;
	voice_t *voice;

	if (!hndl) return 0;
	hob = (REBHOB*)hndl;
	voice = (voice_t*)hob->data;
	if (!voice) return 0;

	debug_print("releasing voice handle: %p\n", (void*)voice);
	release_voice(voice);
	if (voice->text) free(voice->text);
	CLEARS(voice);
	UNMARK_HOB(hob);
	return 0;
}

int VoiceHandle_get_path(REBHOB *hob, REBCNT word, REBCNT *type, RXIARG *arg) {
	voice_t *voice = (voice_t*)hob->data;
	word = RL_FIND_WORD(Speak_arg_words, word);
	switch (word) {
	case W_SPEAK_ARG_NUMBER:
		*type = RXT_INTEGER;
		arg->int64 = voice->number;
		break;
	case W_SPEAK_ARG_NAME: {
		char   *name = voice_current_name(voice);
		REBSER *str  = utf8_to_string(name);
		if (name) free(name);
		if (str == NULL) {
			*type = RXT_NONE;
			break;
		}
		*type = RXT_STRING;
		arg->series = str;
		arg->index  = 0;
		break;
	}
	case W_SPEAK_ARG_RATE:
		*type = RXT_INTEGER;
		arg->int64 = voice->rate;
		break;
	case W_SPEAK_ARG_VOLUME:
		*type = RXT_PERCENT;
		arg->dec64 = voice->volume;
		break;
	case W_SPEAK_ARG_SPEAKINGQ:
		*type = RXT_LOGIC;
		arg->int32a = voice_is_speaking(voice) ? 1 : 0;
		break;
	default:
		return PE_BAD_SELECT;
	}
	return PE_USE;
}

int VoiceHandle_set_path(REBHOB *hob, REBCNT word, REBCNT *type, RXIARG *arg) {
	voice_t *voice = (voice_t*)hob->data;
	double   volume;
	i64      rate;

	word = RL_FIND_WORD(Speak_arg_words, word);
	switch (word) {
	case W_SPEAK_ARG_NUMBER:
		if (*type != RXT_INTEGER) return PE_BAD_SET_TYPE;
		voice_set_number(voice, (int)arg->int64);
		break;
	case W_SPEAK_ARG_RATE:
		if (*type != RXT_INTEGER) return PE_BAD_SET_TYPE;
		// The scale is SAPI's; the macOS backend converts it to words
		// per minute. Out of range values are clipped, not refused.
		rate = arg->int64;
		if (rate < -10) rate = -10; else if (rate > 10) rate = 10;
		voice->rate = (int)rate;
		voice_apply_rate(voice);
		break;
	case W_SPEAK_ARG_VOLUME:
		switch (*type) {
		case RXT_PERCENT:
		case RXT_DECIMAL:
			volume = arg->dec64;
			break;
		case RXT_INTEGER:
			volume = (double)arg->int64 / 100.0;
			break;
		default:
			return PE_BAD_SET_TYPE;
		}
		if (volume < 0.0) volume = 0.0; else if (volume > 1.0) volume = 1.0;
		voice->volume = volume;
		voice_apply_volume(voice);
		break;
	default:
		return PE_BAD_SET;
	}
	return PE_OK;
}

int VoiceHandle_mold(REBHOB *hob, REBSER *str) {
	int len;

	if (!str || !hob || !hob->data) return 0;

	SERIES_TAIL(str) = 0;
	APPEND_STRING(str, "0#%lx", (unsigned long)(uintptr_t)hob->data);
	return len;
}