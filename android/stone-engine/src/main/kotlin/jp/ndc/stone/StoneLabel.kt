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
import androidx.compose.foundation.layout.BoxWithConstraints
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
            if (view.text != text || view.document != null || view.markdown != null) view.text = text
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

/**
 * A [StoneLabelView] in Compose: a text in [markdown], read as
 * [StoneLabelView.markdown] says
 */
@Composable
fun StoneMarkdownLabel(
    markdown: String,
    modifier: Modifier = Modifier,
    style: StoneLabelStyle = StoneLabelStyle(),
    onLinkClick: ((String) -> Unit)? = null,
) {
    AndroidView(
        factory = { StoneLabelView(it) },
        modifier = modifier,
        update = { view ->
            view.style = style
            if (view.markdown != markdown) view.markdown = markdown
            view.onLinkClick = onLinkClick
        },
    )
}

/**
 * A [StoneTextView] in Compose: [value] edited where it is set, each change
 * handed to [onValueChange].
 *
 * It grows with its text: put it in a scroll, horizontal for a vertical
 * text, and it keeps the caret in view
 */
@Composable
fun StoneTextField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    style: StoneLabelStyle = StoneLabelStyle(),
    isEditable: Boolean = true,
    /** Told the selection, in UTF-16, after each change: the same start and end for the caret */
    onSelectionChange: ((start: Int, end: Int) -> Unit)? = null,
) {
    // AndroidView measures a view without the least size it is given: it
    // is handed to the view, which grows from it, so that a vertical text
    // starts at the right of the room it is given
    BoxWithConstraints(modifier) {
        val minimumWidth = constraints.minWidth
        val minimumHeight = constraints.minHeight
        AndroidView(
            factory = { context -> StoneTextView(context).apply { text = value } },
            update = { view ->
                view.minimumWidth = minimumWidth
                view.minimumHeight = minimumHeight
                view.style = style
                if (view.isEditable != isEditable) view.isEditable = isEditable
                view.onTextChanged = null
                if (view.text != value) view.text = value
                view.onTextChanged = onValueChange
                view.onSelectionChanged = onSelectionChange
            },
        )
    }
}
