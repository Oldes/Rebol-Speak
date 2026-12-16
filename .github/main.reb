Rebol [
	purpose: "Specification for the Rebol-Speak CI workflow"
]

name: "Rebol-Speak CI"
nest: %Rebol-Speak.nest
on: [
	push pull_request [branches: [master]]
]
jobs: [
	windows [arch: [x64 x86]]
	macos   [arch: [x64 arm64]]
]
steps: [
	build  "Rebol/Speak extension @ARCH@" %speak-@ARCH@.rebx
	test   %ci-test.r3
	upload %*.rebx*
]
