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

;; list the available system voices, numbered from one
speak/list-voices

;; pick one of them
say/as "Hello world!" 2

;; do not block while the text is being spoken
say/no-wait "Hello world!"
```

`say` returns a handle to the voice it used. Passing it back with `/as` keeps
the same synthesizer - and any state left in it - instead of creating a new
one for every sentence:

```rebol
eva: say/no-wait "Hi!"
say/as "How are you?" :eva

;; the system voice is also readable and writable on the handle
eva/number: 3

;; stop the speech and free the synthesizer (the recycler does it as well,
;; once nothing references the handle anymore)
release eva
```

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

## Extension commands:


#### `list-voices`
Print a list of available system voices

#### `say` `:text`
Converts text to speech and plays it
* `text` `[string!]` The text to be spoken
* `/as`
* `voice` `[integer! handle!]` Specify the voice or handle to use for speech synthesis
* `/no-wait` Do not block execution while the speech is playing


## Used handles and its getters / setters

#### __VOICE-HANDLE__ - System speech synthesizer voice

```rebol
;Refinement       Gets                Sets                          Description
/number           integer!            integer!                      "1-based index of the system voice (0 is the default one)"
```
