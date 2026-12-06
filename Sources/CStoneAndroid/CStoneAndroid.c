/*
CStoneAndroid.c

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

#include "CStoneAndroid.h"

#ifdef __ANDROID__
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

//--------------------------------------------------------------//
// MARK: - Words
//--------------------------------------------------------------//

// The ICU of the system, in the NDK from Android 12 on: looked up when the
// library is running rather than linked, so the engine loads wherever it
// does and goes without words where there is no ICU
typedef void UBreakIterator;
typedef UBreakIterator *(*ubrk_open_t)(int32_t type, const char *locale, const uint16_t *text, int32_t length, int32_t *status);
typedef int32_t (*ubrk_move_t)(UBreakIterator *iterator);
typedef void (*ubrk_close_t)(UBreakIterator *iterator);

static ubrk_open_t ubrk_open_ptr;
static ubrk_move_t ubrk_first_ptr;
static ubrk_move_t ubrk_next_ptr;
static ubrk_move_t ubrk_getRuleStatus_ptr;
static ubrk_close_t ubrk_close_ptr;
static pthread_once_t icu_once = PTHREAD_ONCE_INIT;

static void load_icu(void) {
    void *icu = dlopen("libicu.so", RTLD_NOW | RTLD_LOCAL);
    if (icu == NULL) return;
    ubrk_open_ptr = (ubrk_open_t)dlsym(icu, "ubrk_open");
    ubrk_first_ptr = (ubrk_move_t)dlsym(icu, "ubrk_first");
    ubrk_next_ptr = (ubrk_move_t)dlsym(icu, "ubrk_next");
    ubrk_getRuleStatus_ptr = (ubrk_move_t)dlsym(icu, "ubrk_getRuleStatus");
    ubrk_close_ptr = (ubrk_close_t)dlsym(icu, "ubrk_close");
}

// ICU's names: the kind of iterator, its end, and the statuses a word's end
// is given, from UBRK_WORD_NONE for spaces and punctuation on
enum { UBRK_WORD = 1, UBRK_DONE = -1, UBRK_WORD_NONE_LIMIT = 100 };

int32_t stone_word_ranges(const uint16_t *text, int32_t length, int32_t *ranges, int32_t capacity) {
    pthread_once(&icu_once, load_icu);
    if (ubrk_open_ptr == NULL || ubrk_first_ptr == NULL || ubrk_next_ptr == NULL
        || ubrk_getRuleStatus_ptr == NULL || ubrk_close_ptr == NULL) {
        return -1;
    }

    int32_t status = 0;
    UBreakIterator *iterator = ubrk_open_ptr(UBRK_WORD, "ja", text, length, &status);
    if (iterator == NULL || status > 0) {
        if (iterator != NULL) ubrk_close_ptr(iterator);
        return -1;
    }

    // Each piece between two boundaries, kept where it is a word
    int32_t count = 0;
    int32_t start = ubrk_first_ptr(iterator);
    for (int32_t end = ubrk_next_ptr(iterator); end != UBRK_DONE; start = end, end = ubrk_next_ptr(iterator)) {
        if (ubrk_getRuleStatus_ptr(iterator) < UBRK_WORD_NONE_LIMIT) continue;
        if (count + 2 > capacity) {
            count = -1;
            break;
        }
        ranges[count++] = start;
        ranges[count++] = end;
    }
    ubrk_close_ptr(iterator);
    return count;
}
#endif
