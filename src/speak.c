//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// ===========================================================================
// Entry points for the Rebol/Speak extension module.
//
//   REB_EXT defined ... standalone speak-x64.rebx
//   REB_EXT absent .... compiled into the host
//
// One-time setup lives in Speak_Init(), called from the generated `_init`
// command when the module body evaluates - not from the entry points, so
// that `Options: [delay]` can postpone it until the module is imported.
//
// The entry points themselves (RX_Init, RX_Quit, RX_Abi, RX_Call of the
// library build, OS_Init_Ext_Speak of the embedded one) are generated into
// gen-speak.c.
//

#include "gen-speak.h"
#include "speak.h"

// Symbol of the registered voice handle type. Declared in the generated
// header (from the spec's `c-header:`), defined here.
REBCNT Handle_VoiceHandle = 0;


// Registers the voice handle type. Runs when the module body evaluates, so
// it happens at the same point in both build modes - and only on first
// import under `delay`.
//
// The get_path/set_path accessors are what make `voice/number` work; the
// fields they accept come from the `handles:` block of the specification.
//
// Returns plain TRUE/FALSE, NOT an RXR_* code: RXR_FALSE is 3, which is
// truthy in C. The generated handler raises an error on FALSE, so the import fails.
int Speak_Init(void) {
	REBHSP spec;

	CLEARS(&spec);
	spec.size     = sizeof(voice_t);
	// VoiceHandle_free takes the HOB, not the raw data pointer.
	spec.flags    = HANDLE_REQUIRES_HOB_ON_FREE;
	spec.free     = VoiceHandle_free;
	spec.get_path = VoiceHandle_get_path;
	spec.set_path = VoiceHandle_set_path;
	spec.mold     = VoiceHandle_mold;
	Handle_VoiceHandle = RL_REGISTER_HANDLE_SPEC(cb_cast("voice-handle"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_VoiceHandle)) return FALSE;
	return TRUE;
}