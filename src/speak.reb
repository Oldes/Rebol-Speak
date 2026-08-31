REBOL [
	Title:   "Rebol Speak Extension"
	Name:    speak
	Version: 0.0.1
	Needs:   3.14.1
	Author:  @Oldes
	License: MIT
	Options: [delay]
	Url:     https://github.com/Oldes/Rebol-Speak
	Exports: [say]
	Purpose: {
		Text to speech using the system speech synthesizer
		(SAPI on Windows, NSSpeechSynthesizer on macOS).

		Data only - never evaluated. The C header (gen-speak.h) and the
		command table (gen-speak.c) are generated from this file by
		tools/make-extension.r3.
	}
]

;; ---------------------------------------------------------------------------
;; Banner put on top of the generated files.
logo: {//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// =============================================================================
// NOTE: auto-generated file, do not modify!}

;; ---------------------------------------------------------------------------
;; C-side configuration
;;
;; The struct lives here (and not in speak.h) because the generated header is
;; what every source of the extension includes first - the command sources as
;; well as the platform backends.
;;
;; `rate` and `volume` are kept here rather than read back from the
;; synthesizer, so that they can be set on a handle which has not spoken yet;
;; `speak` applies both before each utterance.
c-header: {
// No ABI 1 related features used in this extension
#undef RL_ABI_VERSION
#define RL_ABI_VERSION 0

extern REBCNT Handle_VoiceHandle;

// One synthesizer plus the text it is speaking. `text` is owned by the
// handle - a NUL terminated UTF-8 string, or a wide string on Windows,
// reallocated on each `say` and released with the handle.
typedef struct voice_t {
	void  *synth;   // NSSpeechSynthesizer* (macOS) or ISpVoice* (Windows)
	void  *text;
	int    number;  // 1-based system voice index, 0 = the default voice
	int    rate;    // -10 to 10, 0 = the default rate
	double volume;  // 0.0 to 1.0
#ifdef TO_MACOS
	// Deliberately `int` and not `BOOL`: reb-c.h makes BOOL an int in the
	// plain C sources but leaves it as Objective-C's signed char in
	// speak-mac.m, which would give this struct two different sizes.
	int    isSpeaking;
#endif
} voice_t;
}

;; ---------------------------------------------------------------------------
;; Handle types and their path accessors.
;;
;; Each row is: NAME, the type read from the field, the type accepted when
;; writing it (`none` for read-only), and a description. The names become the
;; `arg` word list and the W_SPEAK_ARG_* enum used by VoiceHandle_get_path
;; and VoiceHandle_set_path.
handles: [
	voice-handle: [
		"System speech synthesizer voice"
		;NAME      GET              SET                            DESCRIPTION
		number     integer!         integer!                       "1-based index of the system voice (0 is the default one)"
		name      [string! none!]   none                           "Name of the system voice which is being used"
		rate       integer!         integer!                       "Speech rate from -10 (slowest) to 10 (fastest), 0 is the default one"
		volume     percent!        [percent! decimal! integer!]     "Speech volume; a decimal is taken as 0.0 to 1.0 and an integer as 0 to 100"
		speaking?  logic!           none                           "Whether the voice is speaking right now"
	]
]

;; ---------------------------------------------------------------------------
;; Commands. Order is significant - it fixes the command indices.
;; The `_init` command is injected as the first one by the generator.
commands: [
	voices: [
		"Returns a block with names of the available system voices"
	]
	make-voice: [
		"Returns a new voice handle, which may be configured before it is used"
		 /as number [integer!] "1-based index of the system voice"
	]
	say: [
		"Converts text to speech and plays it"
		 text [string!] "The text to be spoken"
		 /as voice [integer! handle!] "Specify the voice or handle to use for speech synthesis"
		 /no-wait "Do not block execution while the speech is playing"
	]
	stop: [
		"Stops the speech of the given voice"
		 voice [handle!] "The voice handle returned by `say`"
	]
]

;; ---------------------------------------------------------------------------
;; Module body. Previously a C string literal with escaped newlines - as a
;; block it is ordinary Rebol code that an editor can indent and check.
mezzanine: [
	;; The voice which `say` uses when it is not given another one. It exists
	;; from the start - no synthesizer is created until something is actually
	;; spoken - so that `speak/voice/rate: 6` works before the first word.
	voice: make-voice

	;; The raw command, kept reachable for a throwaway voice with no state
	;; of its own: `say-command "Hi!"` never touches the default one.
	say-command: :say

	;; NOTE: plain `func` - `function` would collect `voice:` below as a local
	;; and the default voice would never be updated.
	say: func [
		"Converts text to speech and plays it"
		text [string!] "The text to be spoken"
		/as other [integer! handle!] "Use another voice handle, or a system voice number"
		/no-wait "Do not block execution while the speech is playing"
	][
		either as [
			;; an explicit voice is used as it is, and left alone
			either no-wait [say-command/as/no-wait text other][say-command/as text other]
		][
			;; The result is stored back, so that a default voice which was
			;; released is quietly replaced by the new one the command makes.
			voice: either no-wait [say-command/as/no-wait text voice][say-command/as text voice]
		]
	]

	;; The numbering matches what `say/as` expects.
	list-voices: function [
		"Prints a numbered list of the available system voices"
	][
		print "Available Voices:"
		i: 1 foreach voice voices [
			print ajoin [++ i ": " voice]
		]
		exit
	]
]