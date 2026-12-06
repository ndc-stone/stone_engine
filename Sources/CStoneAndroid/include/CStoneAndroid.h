/*
CStoneAndroid.h

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// The parts of the NDK the engine asks where the fonts of the system are,
// and the words of a text. Empty everywhere but on Android
#ifndef CSTONEANDROID_H
#define CSTONEANDROID_H

#ifdef __ANDROID__
#include <stdint.h>
#include <android/font.h>
#include <android/font_matcher.h>
#include <android/system_fonts.h>

/// Finds the words of a text with the ICU of the system, as a reader of
/// Japanese finds them: by its dictionary where no spaces set them apart.
///
/// Writes the start and the end of each word, in UTF-16 units, one after the
/// other into `ranges`, which holds `capacity` of them, and says how many
/// numbers it wrote, or -1 where the system has no ICU to ask or more words
/// than room. Spaces and punctuation between them are no words
int32_t stone_word_ranges(const uint16_t *text, int32_t length, int32_t *ranges, int32_t capacity);
#endif

#endif
