Rebol [
	Title:   "Rebol/Speak extension test"
	Needs:   3.22.5
	Purpose: {
		Audible demonstration of the extension - meant to be run by a human
		with the speakers on. The automated, silent suite which gates CI is
		in %ci-test.r3.

		Usage:
			r3 test.r3
	}
]

print ["Running test on Rebol build:" mold to-block system/build]

;; make sure that we load a fresh extension
try [system/modules/speak: none]

;; a locally built library can be pointed at without installing it
if modules-dir: get-env 'REBOL_MODULES_DIR [
	system/options/modules: dirize to-rebol-file modules-dir
]

speak: import 'speak

? speak

;; The prosody markup is Microsoft's SAPI XML - on macOS NSSpeechSynthesizer
;; would simply read the tags out loud, so those examples are Windows only.
windows?: did find [Windows Win32] system/platform

demo: func ["Prints what is about to be spoken" text [string!]][
	print [as-yellow "say:" mold/flat text]
	text
]

;; Which voice sits at which number is a property of the machine, so a voice
;; for a given language has to be looked up rather than hardcoded. The names
;; carry the locale on macOS ("Monica (es_ES)") and the language spelled out
;; on Windows ("Microsoft Helena Desktop - Spanish (Spain)"), hence a block
;; of patterns instead of one.
voice-for: func [
	"Number of the first system voice whose name matches any of the patterns"
	patterns [block!]
	/local list
][
	list: speak/voices
	repeat i length? list [
		foreach pattern patterns [
			if find list/:i pattern [return i]
		]
	]
	none
]

;;=============================================================================
print as-yellow "^/== Available voices"
;;=============================================================================

;; `voices` returns the names as a block; `list-voices` just prints them.
probe speak/voices
speak/list-voices

;;=============================================================================
print as-yellow "^/== Plain speech"
;;=============================================================================

;; Without /as, `say` uses the module's own voice - `speak/voice`.
say demo text: "Hello world! This is the Rebol speak extension."

;;=============================================================================
print as-yellow "^/== Prosody markup"
;;=============================================================================

either windows? [
	say demo text: {
<emph> boo </emph>! boo!
<rate absspeed="5">
   This text should be spoken at rate five.
   <rate absspeed="-5">
      This text should be spoken at rate negative five.
   </rate>
</rate>
<rate absspeed="10"/>}

	say demo text: "This sounds normal <pitch middle = '-10'/> but the pitch drops half way through"
][
	print as-purple "[skip] SAPI prosody markup (Windows only)"
]

;;=============================================================================
print as-yellow "^/== The default voice"
;;=============================================================================

;; `speak/voice` is the handle `say` falls back to. Everything set on it stays
;; in effect for the following sentences, so /as is only needed when a second
;; voice has to be used side by side with it.
voice: speak/voice
print ["default voice:" mold voice "^/system voice:" voice/number mold voice/name]

;; Voice-id is just "not the default one" - a machine with a single voice
;; falls back to it, which both backends do quietly.
voice/number: voice-id: any [voice-for ["Shelley" "en_US"] 2]
print ["system voice is now:" voice/number mold voice/name]

either windows? [
	say demo "How are you? <pitch middle='-10'/> How are you?<pitch absmiddle='+10'/>How are you?"
	say demo "<pitch absmiddle='-10'/>This is a good day."
][
	say demo "How are you?"
	say demo "This is a good day."
]

;; Changing the system voice on the handle works on both platforms - macOS
;; fixes the voice when the synthesizer is made, so the backend drops it and
;; the next `say` builds a new one.
;;
;; The accented words are deliberate: this is also the only place where the
;; UTF-8 conversion of the text is exercised.
either spanish: voice-for ["es_" "es-" "Spanish" "Espa"][
	voice/number: spanish
	print ["system voice is now:" voice/number mold voice/name]
	say demo text: "Hola muchachos! Cómo están, pobres amigos?"
][
	print as-purple "[skip] no Spanish voice is installed"
]

either czech: voice-for ["cs_CZ" "Czech"][
	voice/number: czech
	print ["system voice is now:" voice/number mold voice/name]
	say demo text: "Ahoj! Já jsem Zuzana."
][
	print as-purple "[skip] no Czech voice is installed"
]

;; reset to default voice:
print "Resetting the voice..."
voice/number: 0
print ["system voice is now:" voice/number mold voice/name]

;;=============================================================================
print as-yellow "^/== Rate and volume"
;;=============================================================================

;; Both are kept on the handle, so they survive a change of voice and can be
;; set before anything has been spoken. The rate goes from -10 to 10.
foreach rate [-6 0 6][
	voice/rate: rate
	say demo ajoin ["This is rate " rate "."]
]
voice/rate: 0

foreach vol [100% 50% 25%][
	voice/volume: vol
	say demo ajoin ["This is volume " vol "."]
]
voice/volume: 100%

;;=============================================================================
print as-yellow "^/== A second voice at the same time"
;;=============================================================================

;; This is what /as is for: another voice, used without disturbing the one
;; `say` falls back to. `make-voice` builds one without speaking anything.
other: speak/make-voice/as voice-id
other/rate: 4

say/as/no-wait demo "I am the other voice, and I am in a hurry." :other
say demo "And I am the default one, still at my own rate."
while [other/speaking?][wait 0.1]

;;=============================================================================
print as-yellow "^/== Stopping"
;;=============================================================================

say/no-wait demo "This sentence is long enough that it will be cut off half way through, somewhere around here."
print ["speaking?" voice/speaking?]
wait 2.5
speak/stop voice
print ["stopped - speaking?" voice/speaking?]

;;=============================================================================
print as-yellow "^/== Releasing"
;;=============================================================================

;; Handles are released by the recycler, which stops the speech and frees the
;; synthesizer. `release` does it right away - including on the module's own
;; voice, which the next `say` then quietly replaces.
release other
release voice
voice: other: none
recycle

say demo "And this comes out of a brand new default voice."

print "done"