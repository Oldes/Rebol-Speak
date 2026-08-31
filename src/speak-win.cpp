//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// ===========================================================================
// Windows speech backend (SAPI).
//

#define _WIN32_WINNT 0x0602 // Set to Windows 8 or later
#define NTDDI_VERSION 0x06020000 // Set to Windows 8 or later
#pragma warning(disable : 4996)

#include <sapi.h>
#include <sphelper.h> // Include this for CLSID_SpVoice and other helpers
#include <stdlib.h>

// System headers above may define their own BYTE_SIZE; Rebol's must win here.
#undef BYTE_SIZE
#include "gen-speak.h"
#include "speak.h"

extern "C" {

	//== helpers ==============================================================

	// Copies a wide string out as a malloc'ed UTF-8 one. The caller frees it.
	static char* utf8_from_wide(LPCWSTR src) {
		int bytes;
		char *out;
		if (!src) return NULL;
		bytes = WideCharToMultiByte(CP_UTF8, 0, src, -1, NULL, 0, NULL, NULL);
		if (bytes <= 0) return NULL;
		out = (char*)malloc((size_t)bytes);
		if (!out) return NULL;
		if (WideCharToMultiByte(CP_UTF8, 0, src, -1, out, bytes, NULL, NULL) <= 0) {
			free(out);
			return NULL;
		}
		return out;
	}

	// The token of a 1-based system voice, or NULL. The caller releases it.
	static ISpObjectToken* voice_token(int number) {
		IEnumSpObjectTokens *pEnum = NULL;
		ISpObjectToken *pToken = NULL;
		if (number < 1) return NULL;
		if (FAILED(SpEnumTokens(SPCAT_VOICES, NULL, NULL, &pEnum))) return NULL;
		if (FAILED(pEnum->Item((ULONG)(number - 1), &pToken))) pToken = NULL;
		pEnum->Release();
		return pToken;
	}

	// Description of a voice token as UTF-8, or NULL. The caller frees it.
	static char* token_name(ISpObjectToken *pToken) {
		LPWSTR pwszName = NULL;
		char *out = NULL;
		if (!pToken) return NULL;
		if (SUCCEEDED(SpGetDescription(pToken, &pwszName))) {
			out = utf8_from_wide(pwszName);
			::CoTaskMemFree(pwszName);
		}
		return out;
	}


	//== system voices ========================================================

	int voice_count(void) {
		IEnumSpObjectTokens *pEnum = NULL;
		ULONG ulCount = 0;
		if (FAILED(SpEnumTokens(SPCAT_VOICES, NULL, NULL, &pEnum))) return 0;
		if (FAILED(pEnum->GetCount(&ulCount))) ulCount = 0;
		pEnum->Release();
		return (int)ulCount;
	}

	char* voice_name(int number) {
		ISpObjectToken *pToken = voice_token(number);
		char *out = token_name(pToken);
		if (pToken) pToken->Release();
		return out;
	}

	char* voice_current_name(voice_t* voice) {
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		ISpObjectToken *pToken = NULL;
		char *out;
		// Nothing has been spoken yet, so report the voice which would be
		// used - or nothing, when that is the system default.
		if (!pVoice) return voice->number > 0 ? voice_name(voice->number) : NULL;
		if (FAILED(pVoice->GetVoice(&pToken))) return NULL;
		out = token_name(pToken);
		if (pToken) pToken->Release();
		return out;
	}


	//== voice settings =======================================================

	int voice_is_speaking(voice_t* voice) {
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		SPVOICESTATUS status;
		if (!pVoice) return 0;
		if (FAILED(pVoice->GetStatus(&status, NULL))) return 0;
		return status.dwRunningState == SPRS_IS_SPEAKING ? 1 : 0;
	}

	void voice_apply_rate(voice_t* voice) {
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		if (!pVoice) return; // applied when the synthesizer is created
		pVoice->SetRate((long)voice->rate);
	}

	void voice_apply_volume(voice_t* voice) {
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		if (!pVoice) return;
		pVoice->SetVolume((USHORT)(voice->volume * 100.0 + 0.5));
	}

	void voice_set_number(voice_t* voice, int number) {
		// SAPI can switch the voice of a live synthesizer, so unlike on
		// macOS nothing has to be rebuilt - `speak` selects it before the
		// next utterance.
		voice->number = number;
	}


	//== speaking =============================================================

	int speak(voice_t* voice, int no_wait) {
		HRESULT hr;
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		DWORD flags = SPF_PURGEBEFORESPEAK | SPF_IS_XML | SPF_PERSIST_XML;

		if (!pVoice) {
			hr = CoCreateInstance(CLSID_SpVoice, NULL, CLSCTX_ALL, IID_ISpVoice, (void **)&pVoice);
			if (FAILED(hr)) return 1;
			voice->synth = pVoice;
		}

		if (voice->number > 0) {
			ISpObjectToken *pSelectedVoice = voice_token(voice->number);
			if (pSelectedVoice) {
				pVoice->SetVoice(pSelectedVoice);
				pSelectedVoice->Release();
			}
		}
		// Both are kept in the handle, so a voice switch cannot lose them.
		voice_apply_rate(voice);
		voice_apply_volume(voice);

		if (no_wait) flags |= SPF_ASYNC;
		hr = pVoice->Speak((WCHAR*)voice->text, flags, NULL);
		return FAILED(hr) ? 1 : 0;
	}

	void stop_voice(voice_t* voice) {
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		// Speaking nothing with PURGEBEFORESPEAK drops whatever is queued.
		if (pVoice) pVoice->Speak(NULL, SPF_PURGEBEFORESPEAK | SPF_ASYNC, NULL);
	}

	void release_voice(voice_t* voice) {
		if (voice == NULL) return;
		ISpVoice *pVoice = (ISpVoice*)voice->synth;
		if (pVoice) {
			pVoice->Speak(NULL, SPF_PURGEBEFORESPEAK | SPF_ASYNC, NULL);
			pVoice->Release();
			voice->synth = NULL;
		}
	}
}