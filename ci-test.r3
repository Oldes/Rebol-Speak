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

;; Every command the extension declares, in the order of the generated
;; dispatch table. `_init` is injected by the generator and hidden, so it is
;; not part of this list.
all-commands: [list-voices say]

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

--test-- "say is exported into the user context"   [command? :say]
--test-- "say is also reachable through the module" [same? :say :speak/say]

--test-- "every command documents itself" [
	missing: copy []
	foreach name all-commands [
		spec: spec-of get in speak name
		unless all [string? first spec  not empty? first spec][append missing name]
	]
	any [empty? missing  reform ["no description:" mold missing]]
]

--test-- "say takes a string, /as and /no-wait" [
	spec: spec-of :say
	all [
		find spec 'text
		find spec /as
		find spec /no-wait
	]
]

;;=============================================================================
group "list-voices"
;;=============================================================================

;; Only that it runs - the list itself depends on the machine.
--test-- "list-voices returns unset" [unset? speak/list-voices]

;;=============================================================================
group "Voice handle"
;;=============================================================================

;; An empty text makes no sound, but still creates and returns the handle,
;; which is what the accessors below need. A machine without a working speech
;; API is a skip, not a failure.
voice: attempt [say/no-wait ""]

either handle? :voice [

	--test-- "say returns a handle" [handle? voice]

	;; The `number` accessor was added with the conversion to the new ABI -
	;; its absence means an older library was imported from somewhere else.
	--test-- "the imported module is the freshly built one" [
		either integer? attempt [voice/number] [true][
			"stale extension loaded - voice-handle has no /number accessor"
		]
	]

	--test-- "a fresh voice uses the default system voice" [0 = voice/number]
	--test-- "voice/number round trip" [
		voice/number: 2
		also voice/number = 2 (voice/number: 0)
	]
	--test-- "voice/number is read through the same path as a literal one" [
		0 = get-field voice 'number
	]

	--test-- "the handle molds through the extension's callback" [
		did find mold voice "0#"
	]

	--test-- "/as reuses the handle instead of making a new one" [
		other: say/as/no-wait "" :voice
		all [handle? other  (mold other) = (mold voice)]
	]
	--test-- "/as with an integer selects a system voice" [
		other: say/as/no-wait "" 1
		all [handle? other  1 = other/number]
	]

	--rejects-- "voice-handle/nonsense"       [voice/nonsense]
	--rejects-- "voice-handle/nonsense write" [voice/nonsense: 1]
	--rejects-- "voice-handle/number write of a wrong type" [voice/number: "2"]

][
	--skip-- "voice handle accessors (no speech synthesizer available)"
]

;;=============================================================================
group "Refusals"
;;=============================================================================

--rejects-- "say with an integer"        [say 42]
--rejects-- "say with none"              [say none]
--rejects-- "say/as with a string voice" [say/as/no-wait "" "2"]
--rejects-- "a command which does not exist" [speak/no-such-command]

summary
