/*
StoneTextView.java

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone.sample;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.fonts.Font;
import android.os.SystemClock;
import android.util.Log;
import android.view.View;

import java.io.File;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;

/**
 * A paragraph set by the engine and drawn glyph by glyph with
 * Canvas.drawGlyphs: the engine says which glyph goes where, and the canvas
 * only puts them there
 */
final class StoneTextView extends View {
    static final String TAG = "StoneEngine";

    private final String text;
    private final boolean isVertical;
    private final float fontSize;
    private final float lineHeightScale = 1.75f;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Map<String, Font> fonts = new HashMap<>();

    // The layout, as the engine handed it over
    private int laidOutWidth = -1;
    private int laidOutHeight = -1;
    private Font[] groupFonts;
    private int[] groupInts;
    private float[] groupSizes;
    private int[] glyphs;
    private float[] positions;
    private float[] info;

    StoneTextView(Context context, String text, boolean isVertical, float fontSize) {
        super(context);
        this.text = text;
        this.isVertical = isVertical;
        this.fontSize = fontSize;
        paint.setColor(Color.BLACK);
    }

    /** The margin around the text, inside the view's own padding */
    private float margin() {
        return 16 * getResources().getDisplayMetrics().density;
    }

    private void layoutIfNeeded() {
        int laidOutFor = getWidth() - getPaddingLeft() - getPaddingRight();
        int laidOutForHeight = getHeight() - getPaddingTop() - getPaddingBottom();
        if (laidOutWidth == laidOutFor && laidOutHeight == laidOutForHeight) return;
        laidOutWidth = laidOutFor;
        laidOutHeight = laidOutForHeight;

        float density = getResources().getDisplayMetrics().density;
        float width = (getWidth() - getPaddingLeft() - getPaddingRight() - 2 * margin()) / density;
        float height = (getHeight() - getPaddingTop() - getPaddingBottom() - 2 * margin()) / density;

        // One character first, which opens the faces: what the first text of
        // all costs, before any of its glyphs are looked up
        long firstStart = SystemClock.elapsedRealtimeNanos();
        Object[] first = StoneEngine.layout("あ", fontSize, lineHeightScale, width, height, isVertical);
        Log.i(TAG, String.format("first character: call %.0f us (engine %.0f us)",
            (SystemClock.elapsedRealtimeNanos() - firstStart) / 1000.0, ((float[]) first[5])[2]));

        long start = SystemClock.elapsedRealtimeNanos();
        Object[] result = StoneEngine.layout(text, fontSize, lineHeightScale, width, height, isVertical);
        long called = SystemClock.elapsedRealtimeNanos();

        String[] paths = (String[]) result[0];
        groupInts = (int[]) result[1];
        groupSizes = (float[]) result[2];
        glyphs = (int[]) result[3];
        positions = (float[]) result[4];
        info = (float[]) result[5];

        groupFonts = new Font[paths.length];
        for (int i = 0; i < paths.length; i++) {
            groupFonts[i] = font(paths[i], groupInts[i * 3]);
            Log.i(TAG, String.format("group %d: %s #%d, %.1f pt, %s, %d glyphs",
                i, paths[i], groupInts[i * 3], groupSizes[i],
                groupInts[i * 3 + 1] != 0 ? "on its side" : "upright", groupInts[i * 3 + 2]));
        }

        // The same paragraph again, now that the faces are open and the
        // glyphs looked up: what laying out costs from then on
        int repeats = 20;
        long repeatStart = SystemClock.elapsedRealtimeNanos();
        float engineMicros = 0;
        for (int i = 0; i < repeats; i++) {
            Object[] again = StoneEngine.layout(text, fontSize, lineHeightScale, width, height, isVertical);
            engineMicros += ((float[]) again[5])[2];
        }
        long repeatEnd = SystemClock.elapsedRealtimeNanos();
        Log.i(TAG, String.format("layout again: call %.0f us (engine %.0f us) on average of %d",
            (repeatEnd - repeatStart) / 1000.0 / repeats, engineMicros / repeats, repeats));

        Log.i(TAG, String.format(
            "layout: %d glyphs in %d groups, call %.0f us (engine %.0f us, grouping %.0f us), size %.1f x %.1f",
            glyphs.length, paths.length, (called - start) / 1000.0, info[2], info[3], info[0], info[1]));
    }

    private Font font(String path, int index) {
        String key = path + "#" + index;
        Font font = fonts.get(key);
        if (font == null && !path.isEmpty()) {
            try {
                font = new Font.Builder(new File(path)).setTtcIndex(index).build();
                fonts.put(key, font);
            } catch (IOException e) {
                Log.e(TAG, "no font at " + path, e);
            }
        }
        return font;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        layoutIfNeeded();
        long start = SystemClock.elapsedRealtimeNanos();

        float density = getResources().getDisplayMetrics().density;
        canvas.save();
        // The engine places the text in the size it was given, vertical text
        // from its right edge
        canvas.translate(getPaddingLeft() + margin(), getPaddingTop() + margin());
        canvas.scale(density, density);

        int glyphOffset = 0;
        for (int group = 0; group < groupFonts.length; group++) {
            int count = groupInts[group * 3 + 2];
            boolean isClockwise = groupInts[group * 3 + 1] != 0;
            Font font = groupFonts[group];
            if (font != null) {
                paint.setTextSize(groupSizes[group]);
                if (isClockwise) {
                    // Laid on its side, each about its own origin
                    for (int i = glyphOffset; i < glyphOffset + count; i++) {
                        float x = positions[i * 2];
                        float y = positions[i * 2 + 1];
                        canvas.save();
                        canvas.rotate(90, x, y);
                        canvas.drawGlyphs(glyphs, i, positions, i * 2, 1, font, paint);
                        canvas.restore();
                    }
                } else {
                    canvas.drawGlyphs(glyphs, glyphOffset, positions, glyphOffset * 2, count, font, paint);
                }
            }
            glyphOffset += count;
        }
        canvas.restore();

        Log.i(TAG, String.format("draw: %.0f us", (SystemClock.elapsedRealtimeNanos() - start) / 1000.0));
    }
}
