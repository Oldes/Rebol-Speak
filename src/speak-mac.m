//   ____  __   __        ______        __
//  / __ \/ /__/ /__ ___ /_  __/__ ____/ /
// / /_/ / / _  / -_|_-<_ / / / -_) __/ _ \
// \____/_/\_,_/\__/___(@)_/  \__/\__/_// /
//  ~~~ oldes.huhuman at gmail.com ~~~ /_/
//
// Project: Rebol/Speak extension
// SPDX-License-Identifier: MIT
// ===========================================================================
// macOS speech backend (NSSpeechSynthesizer).
//

#include <objc/objc.h>
#include <objc/message.h>
#include <Foundation/Foundation.h>
#include <AppKit/AppKit.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

// System headers above define their own BYTE_SIZE; Rebol's must win here.
#undef BYTE_SIZE
#include "gen-speak.h"
#include "speak.h"

// NSSpeechSynthesizer measures the rate in words per minute, while the
// extension speaks SAPI's -10 to 10 scale. This is the rate at 0, and every
// 10 units multiplies it by three - the same span SAPI covers.
#define BASE_WPM 175.0

// Forward declaration of callback function
@interface SpeechSynthDelegate : NSObject <NSSpeechSynthesizerDelegate>
// `int`, not `BOOL` - see the note on voice_t in speak.reb
@property (nonatomic) int *isSpeakingPtr;
@end

@implementation SpeechSynthDelegate
- (void)speechSynthesizer:(NSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finishedSpeaking {
    *(self.isSpeakingPtr) = 0;
}
@end


//== helpers ==================================================================

// Copies an NSString out as a malloc'ed UTF-8 string, which outlives the
// autorelease pool it was made in. The caller frees it.
static char* copy_utf8(NSString *str) {
	const char *utf8;
	char *out;
	if (!str) return NULL;
	utf8 = [str UTF8String];
	if (!utf8) return NULL;
	out = (char*)malloc(strlen(utf8) + 1);
	if (out) strcpy(out, utf8);
	return out;
}

// "Alex (en_US)" - the name alone is not always enough to tell two voices
// of different languages apart.
static NSString* display_name(NSString *identifier) {
	NSDictionary *attrs;
	NSString *name, *lang;
	if (!identifier) return nil;
	attrs = [NSSpeechSynthesizer attributesForVoice:identifier];
	name  = [attrs objectForKey:NSVoiceName];
	lang  = [attrs objectForKey:NSVoiceLocaleIdentifier];
	if (!name) return nil;
	if (!lang) return name;
	return [NSString stringWithFormat:@"%@ (%@)", name, lang];
}


//== system voices ============================================================

int voice_count(void) {
	@autoreleasepool {
		return (int)[[NSSpeechSynthesizer availableVoices] count];
	}
}

char* voice_name(int number) {
	@autoreleasepool {
		NSArray *voices = [NSSpeechSynthesizer availableVoices];
		if (number < 1 || number > (int)[voices count]) return NULL;
		return copy_utf8(display_name(voices[number - 1]));
	}
}

char* voice_current_name(voice_t* voice) {
	@autoreleasepool {
		NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
		if (synthesizer) return copy_utf8(display_name([synthesizer voice]));
		// Nothing has been spoken yet, so report the voice which would be
		// used: the requested one, or the system default.
		if (voice->number > 0) return voice_name(voice->number);
		return copy_utf8(display_name([NSSpeechSynthesizer defaultVoice]));
	}
}


//== voice settings ===========================================================

int voice_is_speaking(voice_t* voice) {
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
	return (synthesizer && [synthesizer isSpeaking]) ? 1 : 0;
}

void voice_apply_rate(voice_t* voice) {
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
	if (!synthesizer) return; // applied when the synthesizer is created
	[synthesizer setRate:(float)(BASE_WPM * pow(3.0, voice->rate / 10.0))];
}

void voice_apply_volume(voice_t* voice) {
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
	if (!synthesizer) return;
	[synthesizer setVolume:(float)voice->volume];
}

void voice_set_number(voice_t* voice, int number) {
	if (voice->number == number) return;
	voice->number = number;
	// A synthesizer keeps the voice it was created with, so it has to go -
	// the next `speak` builds one with the newly selected voice.
	release_voice(voice);
}


//== speaking =================================================================

int speak(voice_t* voice, int no_wait) {
	const char *text = (const char*)voice->text;
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;

	if (!text) return 1;

	@autoreleasepool {
		NSString *nsText = [NSString stringWithUTF8String:text];
		if (!nsText) return 1;
		if (!synthesizer) {
			if (voice->number > 0) {
				NSArray *voices = [NSSpeechSynthesizer availableVoices];
				if (voice->number <= [voices count]) {
					NSString *nsVoiceIdentifier = voices[voice->number-1];
					synthesizer = [[NSSpeechSynthesizer alloc] initWithVoice:nsVoiceIdentifier];
				}
			}
			if (!synthesizer) {
				synthesizer = [[NSSpeechSynthesizer alloc] init];
			}
			if (!synthesizer) return 1;
			voice->synth = synthesizer;
		}
		// Both are kept in the handle, so they survive a synthesizer which
		// was dropped and rebuilt in between.
		voice_apply_rate(voice);
		voice_apply_volume(voice);

		if (no_wait) {
			[synthesizer startSpeakingString:nsText];
		} else {
			// Create delegate instance and link it to the synthesizer
            SpeechSynthDelegate *delegate = [[SpeechSynthDelegate alloc] init];
            delegate.isSpeakingPtr = &(voice->isSpeaking);
            synthesizer.delegate = delegate;

            voice->isSpeaking = 1;
            [synthesizer startSpeakingString:nsText];

            // Run loop to block until speaking is done
            while (voice->isSpeaking) {
                [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            }

            synthesizer.delegate = nil;
            [delegate release];
		}
	}
	return 0;
}

void stop_voice(voice_t* voice) {
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
	if (synthesizer) [synthesizer stopSpeaking];
	// Also releases the run loop above, if `say` is blocking on it.
	voice->isSpeaking = 0;
}

void release_voice(voice_t* voice) {
	//printf("releasing voice..");
	NSSpeechSynthesizer *synthesizer = (NSSpeechSynthesizer*)voice->synth;
	if (synthesizer) {
		[synthesizer stopSpeaking];
		synthesizer.delegate = nil;
		[synthesizer release];
		voice->synth = NULL;
		voice->isSpeaking = 0;
	}
	//puts("done");
}