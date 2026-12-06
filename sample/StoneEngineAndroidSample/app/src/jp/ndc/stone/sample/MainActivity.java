/*
MainActivity.java

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone.sample;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Insets;
import android.os.Bundle;
import android.view.WindowInsets;

/** A paragraph of Japanese set vertically */
public final class MainActivity extends Activity {
    // Natsume Soseki, Wagahai wa neko de aru (1905), in the public domain,
    // with a few Latin words, numbers and emoji to set beside it
    static final String TEXT =
        "　吾輩は猫である。名前はまだ無い。\n"
        + "　どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"
        + "吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪な種族であったそうだ。\n"
        + "　この書生というのは時々我々を捕えて煮て食うという話である。しかしその当時は何という考もなかったから別段恐しいとも思わなかった。"
        + "ただ彼の掌に載せられてスーと持ち上げられた時何だかフワフワした感じがあったばかりである。\n"
        + "　Swift 6.4で組んだ縦書きを、Androidの Canvas に描く。12月6日、2026年。🐈😀🇯🇵";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        StoneTextView view = new StoneTextView(this, TEXT, true, 18);
        view.setBackgroundColor(Color.WHITE);

        // Drawn edge to edge, as an app of API 35 and later is: kept clear
        // of the status and navigation bars
        view.setOnApplyWindowInsetsListener((v, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        setContentView(view);
    }
}
