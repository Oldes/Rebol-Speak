REBOL [
	Title:   "Rebol extension README generator"
	Name:    make-readme
	Version: 0.1.0
	Author:  @Oldes
	License: MIT
	Purpose: {
		Regenerates the reference sections of README.md from the extension's
		declarative specification, so the documentation cannot drift away
		from the commands and handles which are actually built.

		Everything above the "## Extension commands:" heading is hand
		written and left untouched.

		Usage:
			r3 -s tools/make-readme.r3 src/miniaudio.reb
			r3 -s tools/make-readme.r3 src/miniaudio.reb README.md
	}
]

;-- helpers --------------------------------------------------------------------

field: func [
	"Safely reads an optional field of an object"
	spec [block! object!] word [word!]
][
	select spec word
]

raw-block: function [
	"Returns the source text of a top level `name: [...]` field, comments included"
	source [string!]
	name   [string!]
	/local start depth pos char
][
	unless start: find/tail source ajoin [lf name] [return none]
	unless start: find start #"[" [return none]
	pos: next start
	depth: 1
	while [all [depth > 0  not tail? pos]][
		switch pos/1 [
			#"[" [depth: depth + 1]
			#"]" [depth: depth - 1]
			#";" [pos: any [find pos lf  tail pos]]
			#"^"" [pos: any [find next pos #"^""  tail pos]]
		]
		pos: next pos
	]
	trim/auto copy/part next start (index? pos) - (index? next start) - 1
]

;-- command reference ----------------------------------------------------------

commands-doc: function [
	"Formats the `commands:` block as markdown"
	commands [block!]
][
	out: copy ""
	hdr: copy ""
	arg: copy ""
	cmd: desc: a: t: s: r: none

	parse commands [
		any [
			set cmd set-word! into [
				(
					clear hdr clear arg r: none
					append hdr ajoin [LF LF "#### `" to word! cmd "`"]
				)
				set desc opt string!
				any [
					set a word!
					set t opt block!
					set s opt string!
					(
						;; only the arguments before the first refinement
						;; belong to the command's signature
						unless r [append hdr ajoin [" `:" a "`"]]
						append arg ajoin [LF "* `" a "`"]
						if t [append arg ajoin [" `" mold t "`"]]
						if s [append arg ajoin [" " s]]
					)
					|
					set r refinement!
					set s opt string!
					(
						append arg ajoin [LF "* `/" r "`"]
						if s [append arg ajoin [" " s]]
					)
				]
				(
					append out hdr
					append out LF
					append out any [desc ""]
					append out arg
				)
			]
		]
	]
	out
]

;-- handle reference -----------------------------------------------------------

handles-doc: function [
	"Formats the `handles:` block as markdown"
	handles [block!]
][
	out: copy ""
	foreach [name spec] handles [
		append out ajoin [
			LF LF "#### __" uppercase form to word! name "__ - " spec/1 LF
			LF "```rebol"
			LF ";Refinement       Gets                Sets                          Description"
		]
		foreach [key gets sets desc] next spec [
			append out ajoin [
				LF
				#"/" pad key 17
				pad mold gets 20
				pad mold sets 30
				#"^"" desc #"^""
			]
		]
		append out "^/```"
	]
	out
]

;-- main -----------------------------------------------------------------------

build-readme: function [
	"Rewrites the generated part of a README from an extension specification"
	file   [file!] "Extension specification"
	/into
	 readme [file!] "README to update (default: %README.md next to the spec's parent)"
][
	source: read/string file
	src:    load/header file
	hdr:    take src
	spec:   construct src

	unless readme [readme: rejoin [first split-path file %../README.md]]

	doc: ajoin [
		"## Extension commands:"
		LF
		commands-doc any [field spec 'commands []]
		LF LF
		LF "## Used handles and its getters / setters"
		handles-doc any [field spec 'handles []]
	]

	;; The mezzanine is taken as raw text, not as data, so that the comments
	;; explaining the values survive into the documentation.
	if mezz: raw-block source "mezzanine:" [
		append doc ajoin [
			LF LF
			LF "## Other extension values:"
			LF "```rebol"
			LF trim/tail mezz
			LF "```"
		]
	]
	append doc LF

	text: read/string readme
	either found: find text "## Extension commands:" [
		clear found
	][
		append text LF
	]
	append text doc
	write readme text

	print ["README updated:" mold readme]
	readme
]

if all [
	src: attempt [first system/script/args]
	src: attempt [to-real-file src]
][
	either dst: attempt [second system/script/args] [
		build-readme/into src to-real-file dst
	][
		build-readme src
	]
]
