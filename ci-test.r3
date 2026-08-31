Rebol [
	Title:   "Rebol/Speak extension CI test"
	Needs:   3.22.5
	Purpose: {
		Exercises the extension's command surface and the path accessors of
		the `voice-handle` type, because those are resolved through the
		generated word enum where a wrong index is silent - the call still
		succeeds, it just reads the wrong field.

		Nothing here is audible: the only text handed to `say` is empty, so
		the suite can run on a CI machine with no audio output. The audible
		examples live in %test.r3.

		Usage:
			r3 ci-test.r3

		Exits with 1 if any assertion failed, so it can gate CI.
	}
]

print ["Running test on Rebol build:" mold to-block system/build]
system/options/quiet: false
system/options/log/rebol: 4

;; make sure that we load a fresh extension
try [system/modules/speak: none]

if CI?: any [
	"true" = get-env "CI"
	"true" = get-env "GITHUB_ACTIONS"
	"true" = get-env "TRAVIS"
	"true" = get-env "CIRCLECI"
	"true" = get-env "GITLAB_CI"
][
	;; configure modules location for the CI test
	system/options/modules: dirize to-rebol-file any [
		get-env 'REBOL_MODULES_DIR
		what-dir
	]
]

;; Outside CI the default module directory may still hold a previously
;; INSTALLED speak extension, which would be imported instead of the one just
;; built. Honour an explicit directory here too, so a local run can be pointed
;; at the build output without pretending to be a CI runner.
if all [not CI?  modules-dir: get-env 'REBOL_MODULES_DIR][
	system/options/modules: dirize to-rebol-file modules-dir
]

;; import the extension
speak: import 'speak

print as-yellow "Content of the module..."
? speak

;;=============================================================================
;; Minimal self-contained harness
;;=============================================================================

test-count: 0
fail-count: 0
skip-count: 0
failed: copy []

group: func ["Starts a named group of tests" name [string!]][
	print ajoin [lf as-yellow "== " as-yellow name]
]

;; NOTE: plain `func` with explicit locals - `function` would collect the
;; counter set-words as locals and the totals would never move.
;;
;; A test block must EVALUATE to true; anything else counts as a failure and
;; is printed as the detail, so a check can hand back a string saying what
;; went wrong. Never use `return` inside one - it would return from
;; `--test--` itself and the result would never be counted.
--test--: func [
	"Passes when the code block evaluates to true"
	name [string!]
	code [block!]
	/local result
][
	test-count: test-count + 1
	result: try code
	case [
		error? :result [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name]
			print [as-red "      " mold/flat :result]
		]
		:result = true [
			print [as-green "[ ok ]" name]
		]
		true [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name "=>" mold/flat/part :result 60]
		]
	]
	:result
]

--skip--: func ["Counts a test which cannot run here" name [string!]][
	skip-count: skip-count + 1
	print [as-purple "[skip]" name]
]

--rejects--: func [
	"Checks that the code is refused with an error"
	label [string!]
	code  [block!]
][
	--test-- ajoin [label " is refused"] compose/only [error? try (code)]
]

summary: does [
	print ajoin [lf as-yellow "-----------------------------------------------------------------------------"]
	print [
		"tests:" test-count
		as-green ajoin ["passed: " test-count - fail-count - skip-count]
		either fail-count > 0 [as-red ajoin ["failed: " fail-count]][ajoin ["failed: " fail-count]]
		as-purple ajoin ["skipped: " skip-count]
	]
	if fail-count > 0 [
		print as-red ajoin ["^/Failed tests:^/  " mold/flat failed]
	]
	print ""
	quit/return either fail-count > 0 [1][0]
]

;; Reads `handle/field` for a dynamically supplied field name.
;; Paths evaluate parens before dispatching to the handle's get_path, so this
;; goes down exactly the same code path as a literal `voice/number` would.
get-field: func [hndl [handle!] name [word!]][ hndl/(name) ]

;; The commands which are still commands once the module body has run. `say`
;; is one too, but the mezzanine rebinds the word to a wrapper and keeps the
;; command as `say-command` - see the Module surface group below.
all-commands: [voices make-voice stop]

;;=============================================================================
group "Module surface"
;;=============================================================================

--test-- "module imported" [module? speak]

foreach name all-commands [
	--test-- ajoin ["command " name] compose [command? get in speak (to lit-word! name)]
]

;; `_init` is generated, called once when the module body evaluates and then
;; protected/hidden - it must not be reachable from the outside. (The old
;; hand-written extension called this command `init-words`.)
--test-- "_init is hidden"      [none? in speak '_init]
--test-- "init-words is gone"   [none? in speak 'init-words]

;; `say` is wrapped in the mezzanine so that it can fall back to the module's
;; default voice; the raw command stays reachable under another name.
--test-- "say is a mezzanine wrapper" [function? get in speak 'say]
--test-- "the raw say command is kept" [command? get in speak 'say-command]

;; `list-voices` used to be a command; the printing now lives in the module's
;; mezzanine and `voices` is what returns the data.
--test-- "list-voices is a mezzanine function" [function? get in speak 'list-voices]

--test-- "say is exported into the user context"   [function? :say]
--test-- "say is also reachable through the module" [same? :say :speak/say]

--test-- "every command documents itself" [
	missing: copy []
	foreach name compose [(all-commands) say say-command list-voices] [
		spec: spec-of get in speak name
		unless all [string? first spec  not empty? first spec][append missing name]
	]
	any [empty? missing  reform ["no description:" mold missing]]
]

--test-- "say takes a string, /as and /no-wait" [
	probe spec: spec-of :say
	did all [
		find spec 'text
		find spec /as
		find spec /no-wait
	]
]

;;=============================================================================
group "System voices"
;;=============================================================================

--test-- "voices returns a block" [block? voice-list: speak/voices]

either block? :voice-list [
	--test-- "every voice name is a string" [
		bad: copy []
		foreach name voice-list [unless string? name [append bad mold name]]
		any [empty? bad  reform ["not a string:" mold bad]]
	]
	--test-- "no voice name is empty" [
		not find voice-list ""
	]
	print ["Voices reported by the system:" length? voice-list]
][
	--skip-- "voice names (voices returned no block)"
]

--test-- "list-voices prints the list" [unset? speak/list-voices]

;;=============================================================================
group "Voice handle"
;;=============================================================================

;; `make-voice` allocates the handle without touching the speech API, so
;; every accessor below can be checked even where nothing can be spoken.
voice: speak/make-voice

--test-- "make-voice returns a handle" [handle? voice]

;; These accessors were added with the conversion to the new ABI - their
;; absence means an older library was imported from somewhere else.
--test-- "the imported module is the freshly built one" [
	either integer? attempt [voice/rate] [true][
		"stale extension loaded - voice-handle has no /rate accessor"
	]
]

;- number -------------------------------------------------------------------
--test-- "a fresh voice uses the default system voice" [0 = voice/number]
--test-- "voice/number round trip" [
	voice/number: 2
	also voice/number = 2 (voice/number: 0)
]
--test-- "voice/number is read through the same path as a literal one" [
	0 = get-field voice 'number
]
--test-- "make-voice/as selects a system voice" [
	other: speak/make-voice/as 1
	1 = other/number
]

;- rate ---------------------------------------------------------------------
--test-- "a fresh voice is at the default rate" [0 = voice/rate]
--test-- "voice/rate round trip" [
	voice/rate: -3
	also voice/rate = -3 (voice/rate: 0)
]
--test-- "voice/rate is clipped to the -10 to 10 range" [
	voice/rate: 100
	also voice/rate = 10 (voice/rate: 0)
]

;- volume -------------------------------------------------------------------
--test-- "a fresh voice is at full volume" [voice/volume = 100%]
--test-- "voice/volume accepts a percent" [
	voice/volume: 50%
	also voice/volume = 50% (voice/volume: 100%)
]
--test-- "voice/volume takes a decimal as 0.0 - 1.0" [
	voice/volume: 0.25
	also voice/volume = 25% (voice/volume: 100%)
]
--test-- "voice/volume takes an integer as 0 - 100" [
	voice/volume: 25
	also voice/volume = 25% (voice/volume: 100%)
]
--test-- "voice/volume is clipped to the 0 - 100% range" [
	voice/volume: 300%
	also voice/volume = 100% (voice/volume: 100%)
]

;- the read-only fields ------------------------------------------------------
--test-- "voice/speaking? is a logic" [logic? voice/speaking?]
--test-- "a voice which was not used yet is not speaking" [false = voice/speaking?]
--test-- "voice/name reports the voice which is used" [
	any [none? voice/name  string? voice/name]
]

--test-- "the handle molds through the extension's callback" [
	did find mold voice "0#"
]

;- refusals ------------------------------------------------------------------
--rejects-- "voice-handle/nonsense"        [voice/nonsense]
--rejects-- "voice-handle/nonsense write"  [voice/nonsense: 1]
--rejects-- "voice-handle/number write of a wrong type" [voice/number: "2"]
--rejects-- "voice-handle/rate write of a wrong type"   [voice/rate: "fast"]
--rejects-- "voice-handle/volume write of a wrong type" [voice/volume: "loud"]
--rejects-- "voice-handle/name write"      [voice/name: "Alex"]
--rejects-- "voice-handle/speaking? write" [voice/speaking?: true]

;;=============================================================================
group "Default voice"
;;=============================================================================

--test-- "the module has a default voice" [handle? speak/voice]
--test-- "the default voice is not the one make-voice just made" [
	(mold speak/voice) <> (mold voice)
]
--test-- "the default voice is configurable before anything is spoken" [
	speak/voice/rate: 4
	also 4 = speak/voice/rate (speak/voice/rate: 0)
]

;; Everything below needs a working speech synthesizer. An empty text makes no
;; sound, but does create one - a machine without a speech API answers with an
;; error, and is a skip rather than a failure.
either handle? spoken: attempt [say/no-wait ""] [

	--test-- "say uses the default voice when no other is given" [
		(mold spoken) = (mold speak/voice)
	]
	--test-- "the default voice keeps its settings across calls" [
		speak/voice/rate: 4
		say/no-wait ""
		also 4 = speak/voice/rate (speak/voice/rate: 0)
	]
	--test-- "/as with a handle leaves the default voice alone" [
		other: say/as/no-wait "" voice
		all [(mold other) = (mold voice)  (mold speak/voice) <> (mold voice)]
	]
	--test-- "/as with an integer leaves the default voice alone" [
		other: say/as/no-wait "" 1
		all [handle? other  (mold other) <> (mold speak/voice)]
	]
	--test-- "say-command never touches the default voice" [
		other: speak/say-command/no-wait ""
		all [handle? other  (mold other) <> (mold speak/voice)]
	]

	;- stop ------------------------------------------------------------------
	--test-- "stop accepts a voice handle" [unset? speak/stop speak/voice]
	--test-- "the voice is not speaking after stop" [false = speak/voice/speaking?]

	;; Nothing may use the old default handle past this point.
	--test-- "a released default voice is replaced on the next say" [
		release speak/voice
		say/no-wait ""
		all [handle? speak/voice  integer? speak/voice/rate]
	]

][
	--skip-- "speaking through the default voice (no synthesizer available)"
]

;;=============================================================================
group "Refusals"
;;=============================================================================

--rejects-- "say with an integer"        [say 42]
--rejects-- "say with none"              [say none]
--rejects-- "say/as with a string voice" [say/as/no-wait "" "2"]
--rejects-- "stop with a non-handle"     [speak/stop 1]
--rejects-- "stop with a released handle" [
	dead: speak/make-voice
	release dead
	speak/stop dead
]
--rejects-- "a command which does not exist" [speak/no-such-command]

summary