//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// ===========================================================================
// Shared between the entry points (speak.c), the command implementations
// (speak-commands.c) and the platform backends (speak-win.cpp, speak-mac.m).
//
// The voice_t struct and the `Handle_VoiceHandle` extern come from the
// generated header, via the specification's `c-header:` field, so include
// "gen-speak.h" before this file.
//

#ifndef SPEAK_EXT_H
#define SPEAK_EXT_H

//== platform backend =========================================================
// Implemented once per system: speak-win.cpp (SAPI) and speak-mac.m
// (NSSpeechSynthesizer). Declared with C linkage, because speak-win.cpp is
// compiled as C++.
//
// Rate and volume live in voice_t and are applied by `speak` before each
// utterance, so that they can also be set on a voice which has not spoken
// yet. The apply functions are no-ops while there is no synthesizer.

#ifdef __cplusplus
extern "C" {
#endif

// Number of system voices, or 0 when there is no speech API at all.
int   voice_count(void);

// Name of the given 1-based system voice, and of the one a handle uses.
// Both return a malloc'ed UTF-8 string which the caller frees, or NULL.
char *voice_name(int number);
char *voice_current_name(voice_t *voice);

// Speaks voice->text. Returns 0 on success, non-zero when no synthesizer
// could be created. Blocks until the speech is over unless no_wait is set.
int   speak(voice_t *voice, int no_wait);

void  stop_voice(voice_t *voice);
void  release_voice(voice_t *voice);

int   voice_is_speaking(voice_t *voice);
void  voice_apply_rate(voice_t *voice);
void  voice_apply_volume(voice_t *voice);

// Selects a system voice. Which is not just an assignment everywhere: on
// macOS the voice is fixed when the synthesizer is created, so the backend
// drops it and lets the next `speak` build a new one.
void  voice_set_number(voice_t *voice, int number);

#ifdef __cplusplus
}
#endif

//== handle callbacks =========================================================
// Callbacks of the voice handle, named after the handle type - not after the
// extension, which owns Speak_Init() and the generated symbols.
// Registered by Speak_Init(); implemented in speak-commands.c.

int VoiceHandle_free(void *hndl);
int VoiceHandle_get_path(REBHOB *hob, REBCNT word, REBCNT *type, RXIARG *arg);
int VoiceHandle_set_path(REBHOB *hob, REBCNT word, REBCNT *type, RXIARG *arg);
int VoiceHandle_mold(REBHOB *hob, REBSER *str);

// Speak_Init() is declared in gen-speak.h - the generated `_init` handler
// calls it, and every extension is required to define one.

#ifndef REB_EXT
// Embedded build only - called from host-main.c under INCLUDE_EXT_SPEAK.
RL_API void OS_Init_Ext_Speak(void);
#endif

#endif // SPEAK_EXT_H