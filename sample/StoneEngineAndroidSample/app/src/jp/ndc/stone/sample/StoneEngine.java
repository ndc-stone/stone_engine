/*
StoneEngine.java

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone.sample;

/** The engine, which is Swift, as Java calls it */
final class StoneEngine {
    static {
        System.loadLibrary("c++_shared");
        System.loadLibrary("StoneEngineJNI");
    }

    private StoneEngine() {}

    /**
     * Sets the text and lays it out. What comes back is said in
     * StoneEngineJNI.swift: the font files, the groups of glyphs, their
     * sizes, the glyphs, where they go, and how long it took
     */
    static native Object[] layout(String text, float fontSize, float lineHeightScale, float width, float height, boolean isVertical);
}
