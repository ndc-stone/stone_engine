/*
StoneLabel.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import android.graphics.drawable.Drawable
import android.view.View
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView

/**
 * A [StoneLabelView] in Compose: a plain [text] set as [style] says.
 *
 * Sized to its text where the modifier leaves it to: a vertical text as wide
 * as its lines come to in the height it is given
 */
@Composable
fun StoneLabel(
    text: String,
    modifier: Modifier = Modifier,
    style: StoneLabelStyle = StoneLabelStyle(),
    onLinkClick: ((String) -> Unit)? = null,
) {
    AndroidView(
        factory = { StoneLabelView(it) },
        modifier = modifier,
        update = { view ->
            view.style = style
            if (view.text != text || view.document != null) view.text = text
            view.onLinkClick = onLinkClick
        },
    )
}

/**
 * A [StoneLabelView] in Compose: a rich [document].
 *
 * The images the document sets are drawn from [imageProvider], and the views
 * it sets are asked of [attachmentView]: a ComposeView sets Compose content
 * among the characters
 */
@Composable
fun StoneLabel(
    document: StoneDocument,
    modifier: Modifier = Modifier,
    style: StoneLabelStyle = StoneLabelStyle(),
    onLinkClick: ((String) -> Unit)? = null,
    imageProvider: ((String) -> Drawable?)? = null,
    attachmentView: ((String) -> View?)? = null,
) {
    AndroidView(
        factory = { StoneLabelView(it) },
        modifier = modifier,
        update = { view ->
            view.style = style
            if (view.document != document) view.document = document
            view.onLinkClick = onLinkClick
            if (view.imageProvider !== imageProvider) view.imageProvider = imageProvider
            if (view.attachmentViewProvider !== attachmentView) view.attachmentViewProvider = attachmentView
        },
    )
}
