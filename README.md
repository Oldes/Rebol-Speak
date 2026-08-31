[![rebol-speak](https://github.com/user-attachments/assets/351c5178-62d7-4e69-b1aa-1e1b4571d67b)](https://github.com/Oldes/Rebol-Speak)

[![Rebol-Speak CI](https://github.com/Oldes/Rebol-Speak/actions/workflows/main.yml/badge.svg)](https://github.com/Oldes/Rebol-Speak/actions/workflows/main.yml)
[![Gitter](https://badges.gitter.im/rebol3/community.svg)](https://app.gitter.im/#/room/#Rebol3:gitter.im)
[![Zulip](https://img.shields.io/badge/zulip-join_chat-brightgreen.svg)](https://rebol.zulipchat.com/)

# Rebol/Speak

Speak extension for [Rebol3](https://github.com/Oldes/Rebol3) (version 3.14.1 and higher)

Text to speech using the system speech synthesizer - SAPI on Windows and
`NSSpeechSynthesizer` on macOS. There is no Linux backend yet.

## Usage
```rebol
import speak

say "Hello world!"

;; the available system voices, numbered from one
probe speak/voices
;; ["Alex (en_US)" "Anna (de_DE)" "Zuzana (cs_CZ)" ...]

;; or just print them, one per line
speak/list-voices

;; do not block while the text is being spoken
say/no-wait "Hello world!"
```

`say` speaks through the module's own voice, `speak/voice`, and that is where
it is configured. The settings stay in effect for every following sentence:

```rebol
speak/voice/number: 3        ;; one of the system voices, 0 is the default one
speak/voice/rate:  -4        ;; -10 (slowest) to 10 (fastest), 0 is the default
speak/voice/volume: 60%      ;; a decimal is taken as 0.0 - 1.0, an integer as 0 - 100

say "Slow, quiet, and in the third system voice."

;; the voice also reports what it is doing
probe speak/voice/name       ;; the system voice which is being used
probe speak/voice/speaking?  ;; true while a /no-wait speech is still running

;; cut the current speech short
speak/stop speak/voice
```

`rate` and `volume` are kept on the handle rather than in the synthesizer, so
they can be set before anything has been spoken and survive a change of voice.

`/as` is for a second voice used beside the default one. `make-voice` builds a
handle without speaking anything, so it can be set up in advance, and `say`
returns the handle it used:

```rebol
other: speak/make-voice/as 2
other/rate: 4

say/as/no-wait "I am the other voice, and I am in a hurry." :other
say "And I am the default one, still at my own rate."

;; stop and free the synthesizer (the recycler does it as well, once nothing
;; references the handle anymore)
release other
```

Releasing `speak/voice` itself is allowed too - the next `say` quietly makes a
new one.

On Windows the text may carry [SAPI XML markup](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ee431815(v=vs.85)):

```rebol
say "This sounds normal <pitch middle='-10'/> but the pitch drops half way through"
```

## Building

The extension is built with the [Siskin builder](https://github.com/Siskin-framework/Builder):

```
siskin Rebol-Speak.nest
```

`%src/gen-speak.h` and `%src/gen-speak.c` - the command table, the word enums
and the module's mezzanine code - are generated from the declarative
specification in `%src/speak.reb` by `%make-extension.r3`, which the nest file
runs before the compilation.

The command and handle reference below is appended to this file from the very
same specification by `%make-readme.r3`, which the nest file runs as well -
everything from the `## Extension commands:` heading on is regenerated at each
build and should not be edited by hand.
## Extension commands:


#### `voices`
Returns a block with names of the available system voices

#### `make-voice`
Returns a new voice handle, which may be configured before it is used
* `/as`
* `number` `[integer!]` 1-based index of the system voice

#### `say` `:text`
Converts text to speech and plays it
* `text` `[string!]` The text to be spoken
* `/as`
* `voice` `[integer! handle!]` Specify the voice or handle to use for speech synthesis
* `/no-wait` Do not block execution while the speech is playing

#### `stop` `:voice`
Stops the speech of the given voice
* `voice` `[handle!]` The voice handle returned by `say`


## Used handles and its getters / setters

#### __VOICE-HANDLE__ - System speech synthesizer voice

```rebol
;Refinement       Gets                Sets                          Description
/number           integer!            integer!                      "1-based index of the system voice (0 is the default one)"
/name             [string! none!]     none                          "Name of the system voice which is being used"
/rate             integer!            integer!                      "Speech rate from -10 (slowest) to 10 (fastest), 0 is the default one"
/volume           percent!            [percent! decimal! integer!]  "Speech volume; a decimal is taken as 0.0 to 1.0 and an integer as 0 to 100"
/speaking?        logic!              none                          "Whether the voice is speaking right now"
```


## Other extension values:
```rebol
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
	i: 1
	foreach voice voices [
		print [ajoin [++ i ":"] voice]
	]
	exit
]
```
