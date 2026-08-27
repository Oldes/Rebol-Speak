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
	print [as-yellow "say:" mold/flat/part text 60]
]

;;=============================================================================
print as-yellow "^/== Available voices"
;;=============================================================================

speak/list-voices

;;=============================================================================
print as-yellow "^/== Plain speech"
;;=============================================================================

demo text: "Hello world! This is the Rebol speak extension."
say text

;;=============================================================================
print as-yellow "^/== Prosody markup"
;;=============================================================================

either windows? [
	demo text: {
<emph> boo </emph>! boo!
<rate absspeed="5">
   This text should be spoken at rate five.
   <rate absspeed="-5">
      This text should be spoken at rate negative five.
   </rate>
</rate>
<rate absspeed="10"/>}
	say text

	demo text: "This sounds normal <pitch middle = '-10'/> but the pitch drops half way through"
	say text
][
	print as-purple "[skip] SAPI prosody markup (Windows only)"
]

;;=============================================================================
print as-yellow "^/== Reusing a voice handle"
;;=============================================================================

;; `say` returns a handle to the voice it used. Passing it back with /as keeps
;; the same synthesizer - and with it the state left by the markup above -
;; instead of creating a new one for every sentence.
eva: say/as/no-wait either windows? ["<rate speed='2'/>"][""] 2
print ["voice handle:" mold eva "using system voice number:" eva/number]

either windows? [
	say/as "How are you? <pitch middle='-10'/> How are you?<pitch absmiddle='+10'/>How are you?" :eva
	say/as "<pitch absmiddle='-10'/>This is a good day." :eva
][
	say/as "How are you? How are you? How are you?" :eva
	say/as "This is a good day." :eva
]

;; The system voice can also be changed on an existing handle. It takes effect
;; the next time the synthesizer picks a voice, which on macOS means the next
;; handle - there the voice is chosen when the synthesizer is created.
eva/number: 3
say/as "Holla muchachos! Pobre amigos." :eva

esp: say/as "Holla muchachos! Pobre amigos." 3
print ["second voice handle:" mold esp "using system voice number:" esp/number]

;;=============================================================================
print as-yellow "^/== Releasing"
;;=============================================================================

;; Handles are released by the recycler, which stops the speech and frees the
;; synthesizer. `release` does it right away.
release eva
eva: esp: none
recycle

print "done"
