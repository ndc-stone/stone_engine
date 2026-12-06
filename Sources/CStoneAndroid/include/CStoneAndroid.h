/*
CStoneAndroid.h

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

// The parts of the NDK the engine asks where the fonts of the system are.
// Empty everywhere but on Android
#ifndef CSTONEANDROID_H
#define CSTONEANDROID_H

#ifdef __ANDROID__
#include <android/font.h>
#include <android/font_matcher.h>
#include <android/system_fonts.h>
#endif

#endif
