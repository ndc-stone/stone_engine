/*
StoneDocument.kt

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

package jp.ndc.stone

import androidx.annotation.ColorInt

/**
 * A rich text: blocks of paragraphs, boxes round blocks, images and views
 * set in the text or beside it, and tables. The engine's own STDocument, as
 * Kotlin writes it, with [stoneDocument] to build one:
 *
 * ```
 * val document = stoneDocument {
 *     paragraph {
 *         text("吾輩は")
 *         bold { text("猫") }
 *         text("である。")
 *         ruby("名前", "なまえ")
 *         link("https://example.com") { text("リンク") }
 *     }
 * }
 * ```
 */
data class StoneDocument(val blocks: List<StoneBlock>) {
    internal fun toJson(): String = buildString {
        append("{\"blocks\":")
        appendBlocks(blocks)
        append('}')
    }
}

sealed interface StoneBlock {
    data class Paragraph(val inlines: List<StoneInline>, val style: StoneParagraphStyle = StoneParagraphStyle()) : StoneBlock
    data class Box(val blocks: List<StoneBlock>, val style: StoneBoxStyle = StoneBoxStyle()) : StoneBlock
    data class Attachment(val attachment: StoneAttachment) : StoneBlock
    data class Float(val attachment: StoneAttachment, val side: StoneFloatSide = StoneFloatSide.START, val margin: kotlin.Float = 1f) : StoneBlock
    data class Table(val rows: List<List<StoneTableCell>>, val headerRowCount: Int = 0, val style: StoneTableStyle = StoneTableStyle()) : StoneBlock
}

sealed interface StoneInline {
    data class Text(val text: String) : StoneInline
    data class Span(val style: StoneStyle, val inlines: List<StoneInline>) : StoneInline
    data class Link(val value: String, val inlines: List<StoneInline>) : StoneInline
    data class Ruby(val base: String, val reading: String) : StoneInline
    data object LineBreak : StoneInline
    data class Attachment(val attachment: StoneAttachment) : StoneInline
}

/** How characters are drawn. Null leaves what they are set in as it is */
data class StoneStyle(
    @ColorInt val color: Int? = null,
    val isBold: Boolean? = null,
    /** Smaller than the text, 1 or less */
    val fontScale: kotlin.Float? = null,
    val verticalPosition: StoneVerticalPosition? = null,
    @ColorInt val backgroundColor: Int? = null,
    val lineDecoration: StoneLineDecoration? = null,
    val emphasisMark: StoneEmphasisMark? = null,
    /** The face the characters are set in, by its PostScript name. A character it has no glyph for keeps its own */
    val fontName: String? = null,
    /** A face for each script, by PostScript name: the script's face where it has one here, fontName where not */
    val fontNames: Map<StoneScript, String>? = null,
)

enum class StoneVerticalPosition { NORMAL, SUPERSCRIPT, SUBSCRIPT }
enum class StoneLineDecoration { UNDERLINE, STRIKETHROUGH }
enum class StoneEmphasisMark { SESAME, DOT, CIRCLE }

/** Indents in ems, spaces in lines */
data class StoneParagraphStyle(
    val textAlign: StoneTextAlign? = null,
    val firstLineIndent: kotlin.Float = 0f,
    val startIndent: kotlin.Float = 0f,
    val endIndent: kotlin.Float = 0f,
    val spaceBefore: Int = 0,
    val spaceAfter: Int = 0,
    val clear: StoneFloatClear = StoneFloatClear.NONE,
)

/** A box round blocks: margins and paddings in ems along the lines, in lines across them */
data class StoneBoxStyle(
    val startMargin: kotlin.Float = 0f,
    val endMargin: kotlin.Float = 0f,
    val startPadding: kotlin.Float = 0f,
    val endPadding: kotlin.Float = 0f,
    val spaceBefore: Int = 0,
    val spaceAfter: Int = 0,
    val paddingBefore: Int = 0,
    val paddingAfter: Int = 0,
    @ColorInt val backgroundColor: Int? = null,
    @ColorInt val borderColor: Int? = null,
    val borderWidth: kotlin.Float = 1f,
    /** Bits: 1 start, 2 end, 4 before, 8 after */
    val borderEdges: Int = 0b1111,
)

/** An image (drawn from [StoneLabelView.imageProvider]) or a view (from [StoneLabelView.attachmentViewProvider]), known by [id], in dp */
data class StoneAttachment(
    val kind: Kind,
    val id: String,
    val width: kotlin.Float,
    val height: kotlin.Float,
    val alignment: Alignment = Alignment.CENTER,
) {
    enum class Kind { IMAGE, VIEW }
    enum class Alignment { CENTER, BASELINE }

    companion object {
        fun image(id: String, width: kotlin.Float, height: kotlin.Float, alignment: Alignment = Alignment.CENTER) =
            StoneAttachment(Kind.IMAGE, id, width, height, alignment)

        fun view(id: String, width: kotlin.Float, height: kotlin.Float, alignment: Alignment = Alignment.CENTER) =
            StoneAttachment(Kind.VIEW, id, width, height, alignment)
    }
}

enum class StoneFloatSide { START, END }
enum class StoneFloatClear { NONE, START, END, BOTH }

data class StoneTableCell(
    val blocks: List<StoneBlock>,
    val rowSpan: Int = 1,
    val columnSpan: Int = 1,
    @ColorInt val backgroundColor: Int? = null,
)

/** A column's width: [Auto] from its cells, [Fixed] in dp, [Fraction] of what is left */
sealed interface StoneColumnWidth {
    data object Auto : StoneColumnWidth
    data class Fixed(val width: kotlin.Float) : StoneColumnWidth
    data class Fraction(val fraction: kotlin.Float) : StoneColumnWidth
}

data class StoneTableColumn(val width: StoneColumnWidth = StoneColumnWidth.Auto, val textAlign: StoneTextAlign? = null)

data class StoneTableStyle(
    val columns: List<StoneTableColumn> = emptyList(),
    val fillsWidth: Boolean = false,
    /** Ems a column is long at the least, where a line of its cells is; null for no least */
    val minimumColumnLength: kotlin.Float? = null,
    val cellPadding: kotlin.Float = 0.5f,
    val cellPaddingBefore: Int = 0,
    val cellPaddingAfter: Int = 0,
    val spaceBefore: Int = 0,
    val spaceAfter: Int = 0,
    /** Null for the engine's own grey; [hasBorder] false for none */
    @ColorInt val borderColor: Int? = null,
    val hasBorder: Boolean = true,
    val borderWidth: kotlin.Float = 1f,
    @ColorInt val backgroundColor: Int? = null,
    @ColorInt val headerBackgroundColor: Int? = null,
)

//--------------------------------------------------------------//
// Builder
//--------------------------------------------------------------//

@DslMarker
annotation class StoneDocumentDsl

fun stoneDocument(content: StoneBlocksBuilder.() -> Unit): StoneDocument =
    StoneDocument(StoneBlocksBuilder().apply(content).blocks)

@StoneDocumentDsl
class StoneBlocksBuilder {
    internal val blocks = mutableListOf<StoneBlock>()

    fun paragraph(style: StoneParagraphStyle = StoneParagraphStyle(), content: StoneInlinesBuilder.() -> Unit) {
        blocks += StoneBlock.Paragraph(StoneInlinesBuilder().apply(content).inlines, style)
    }

    /** A paragraph of each line of the text */
    fun text(text: String, style: StoneParagraphStyle = StoneParagraphStyle()) {
        for (line in text.split('\n')) {
            blocks += StoneBlock.Paragraph(listOf(StoneInline.Text(line)), style)
        }
    }

    fun box(style: StoneBoxStyle = StoneBoxStyle(), content: StoneBlocksBuilder.() -> Unit) {
        blocks += StoneBlock.Box(StoneBlocksBuilder().apply(content).blocks, style)
    }

    fun attachment(attachment: StoneAttachment) {
        blocks += StoneBlock.Attachment(attachment)
    }

    fun float(attachment: StoneAttachment, side: StoneFloatSide = StoneFloatSide.START, margin: Float = 1f) {
        blocks += StoneBlock.Float(attachment, side, margin)
    }

    fun table(headerRowCount: Int = 0, style: StoneTableStyle = StoneTableStyle(), content: StoneTableBuilder.() -> Unit) {
        blocks += StoneBlock.Table(StoneTableBuilder().apply(content).rows, headerRowCount, style)
    }
}

@StoneDocumentDsl
class StoneInlinesBuilder {
    internal val inlines = mutableListOf<StoneInline>()

    fun text(text: String) {
        inlines += StoneInline.Text(text)
    }

    fun span(style: StoneStyle, content: StoneInlinesBuilder.() -> Unit) {
        inlines += StoneInline.Span(style, StoneInlinesBuilder().apply(content).inlines)
    }

    fun bold(content: StoneInlinesBuilder.() -> Unit) = span(StoneStyle(isBold = true), content)

    fun color(@ColorInt color: Int, content: StoneInlinesBuilder.() -> Unit) = span(StoneStyle(color = color), content)

    fun emphasis(mark: StoneEmphasisMark = StoneEmphasisMark.SESAME, content: StoneInlinesBuilder.() -> Unit) =
        span(StoneStyle(emphasisMark = mark), content)

    fun link(value: String, content: StoneInlinesBuilder.() -> Unit) {
        inlines += StoneInline.Link(value, StoneInlinesBuilder().apply(content).inlines)
    }

    fun ruby(base: String, reading: String) {
        inlines += StoneInline.Ruby(base, reading)
    }

    fun lineBreak() {
        inlines += StoneInline.LineBreak
    }

    fun attachment(attachment: StoneAttachment) {
        inlines += StoneInline.Attachment(attachment)
    }
}

@StoneDocumentDsl
class StoneTableBuilder {
    internal val rows = mutableListOf<List<StoneTableCell>>()

    fun row(content: StoneTableRowBuilder.() -> Unit) {
        rows += StoneTableRowBuilder().apply(content).cells
    }
}

@StoneDocumentDsl
class StoneTableRowBuilder {
    internal val cells = mutableListOf<StoneTableCell>()

    fun cell(text: String, rowSpan: Int = 1, columnSpan: Int = 1, @ColorInt backgroundColor: Int? = null) {
        cells += StoneTableCell(listOf(StoneBlock.Paragraph(listOf(StoneInline.Text(text)))), rowSpan, columnSpan, backgroundColor)
    }

    fun cell(rowSpan: Int = 1, columnSpan: Int = 1, @ColorInt backgroundColor: Int? = null, content: StoneBlocksBuilder.() -> Unit) {
        cells += StoneTableCell(StoneBlocksBuilder().apply(content).blocks, rowSpan, columnSpan, backgroundColor)
    }
}

//--------------------------------------------------------------//
// JSON, as DocumentJSON.swift reads it
//--------------------------------------------------------------//

private fun StringBuilder.appendString(value: String) {
    append('"')
    for (char in value) {
        when (char) {
            '"' -> append("\\\"")
            '\\' -> append("\\\\")
            '\n' -> append("\\n")
            '\r' -> append("\\r")
            '\t' -> append("\\t")
            else -> if (char < ' ') append("\\u%04x".format(char.code)) else append(char)
        }
    }
    append('"')
}

/** Writes the fields given that are not null, as a JSON object */
private fun StringBuilder.appendObject(vararg fields: Pair<String, Any?>) {
    append('{')
    var first = true
    for ((key, value) in fields) {
        if (value == null) continue
        if (!first) append(',')
        first = false
        appendString(key)
        append(':')
        when (value) {
            is String -> appendString(value)
            is Boolean, is Int, is Long -> append(value.toString())
            is Float -> append(value.toString())
            is Double -> append(value.toString())
            is List<*> -> {
                append('[')
                value.forEachIndexed { index, item ->
                    if (index > 0) append(',')
                    append(item.toString())
                }
                append(']')
            }
            else -> append(value.toString())
        }
    }
    append('}')
}

private fun StringBuilder.appendBlocks(blocks: List<StoneBlock>) {
    append('[')
    blocks.forEachIndexed { index, block ->
        if (index > 0) append(',')
        appendBlock(block)
    }
    append(']')
}

private fun StringBuilder.appendInlines(inlines: List<StoneInline>) {
    append('[')
    inlines.forEachIndexed { index, inline ->
        if (index > 0) append(',')
        appendInline(inline)
    }
    append(']')
}

private fun StringBuilder.appendBlock(block: StoneBlock) {
    when (block) {
        is StoneBlock.Paragraph -> {
            append("{\"p\":{\"in\":")
            appendInlines(block.inlines)
            append(",\"style\":")
            appendParagraphStyle(block.style)
            append("}}")
        }
        is StoneBlock.Box -> {
            append("{\"box\":{\"blocks\":")
            appendBlocks(block.blocks)
            append(",\"style\":")
            val s = block.style
            appendObject(
                "startMargin" to s.startMargin, "endMargin" to s.endMargin,
                "startPadding" to s.startPadding, "endPadding" to s.endPadding,
                "spaceBefore" to s.spaceBefore, "spaceAfter" to s.spaceAfter,
                "paddingBefore" to s.paddingBefore, "paddingAfter" to s.paddingAfter,
                "background" to s.backgroundColor, "border" to s.borderColor,
                "borderWidth" to s.borderWidth, "borderEdges" to s.borderEdges,
            )
            append("}}")
        }
        is StoneBlock.Attachment -> {
            append("{\"att\":")
            appendAttachment(block.attachment)
            append('}')
        }
        is StoneBlock.Float -> {
            append("{\"float\":{\"att\":")
            appendAttachment(block.attachment)
            append(",\"side\":${block.side.ordinal},\"margin\":${block.margin}}}")
        }
        is StoneBlock.Table -> {
            append("{\"table\":{\"rows\":[")
            block.rows.forEachIndexed { rowIndex, row ->
                if (rowIndex > 0) append(',')
                append('[')
                row.forEachIndexed { cellIndex, cell ->
                    if (cellIndex > 0) append(',')
                    append("{\"blocks\":")
                    appendBlocks(cell.blocks)
                    append(",\"rowSpan\":${cell.rowSpan},\"colSpan\":${cell.columnSpan}")
                    cell.backgroundColor?.let { append(",\"background\":$it") }
                    append('}')
                }
                append(']')
            }
            append("],\"header\":${block.headerRowCount},\"style\":")
            val s = block.style
            appendObject(
                "columns" to s.columns.map {
                    when (val width = it.width) {
                        StoneColumnWidth.Auto -> 0f
                        is StoneColumnWidth.Fixed -> width.width
                        is StoneColumnWidth.Fraction -> -width.fraction
                    }
                },
                "columnAligns" to s.columns.map { it.textAlign?.ordinal ?: -1 },
                "fillsWidth" to s.fillsWidth, "minimumColumnLength" to s.minimumColumnLength,
                "cellPadding" to s.cellPadding,
                "cellPaddingBefore" to s.cellPaddingBefore, "cellPaddingAfter" to s.cellPaddingAfter,
                "spaceBefore" to s.spaceBefore, "spaceAfter" to s.spaceAfter,
                "border" to s.borderColor, "noBorder" to !s.hasBorder, "borderWidth" to s.borderWidth,
                "background" to s.backgroundColor, "headerBackground" to s.headerBackgroundColor,
            )
            append("}}")
        }
    }
}

private fun StringBuilder.appendParagraphStyle(style: StoneParagraphStyle) {
    appendObject(
        "align" to style.textAlign?.ordinal,
        "firstIndent" to style.firstLineIndent, "startIndent" to style.startIndent, "endIndent" to style.endIndent,
        "spaceBefore" to style.spaceBefore, "spaceAfter" to style.spaceAfter,
        "clear" to style.clear.ordinal,
    )
}

private fun StringBuilder.appendInline(inline: StoneInline) {
    when (inline) {
        is StoneInline.Text -> {
            append("{\"t\":")
            appendString(inline.text)
            append('}')
        }
        is StoneInline.Span -> {
            append("{\"span\":{\"style\":")
            val s = inline.style
            appendObject(
                "color" to s.color, "bold" to s.isBold, "scale" to s.fontScale,
                "position" to s.verticalPosition?.ordinal, "background" to s.backgroundColor,
                "line" to s.lineDecoration?.ordinal, "mark" to s.emphasisMark?.ordinal,
                "font" to s.fontName,
                "fontLatin" to s.fontNames?.get(StoneScript.LATIN),
                "fontJapanese" to s.fontNames?.get(StoneScript.JAPANESE),
            )
            append(",\"in\":")
            appendInlines(inline.inlines)
            append("}}")
        }
        is StoneInline.Link -> {
            append("{\"link\":{\"value\":")
            appendString(inline.value)
            append(",\"in\":")
            appendInlines(inline.inlines)
            append("}}")
        }
        is StoneInline.Ruby -> {
            append("{\"ruby\":{\"base\":")
            appendString(inline.base)
            append(",\"reading\":")
            appendString(inline.reading)
            append("}}")
        }
        StoneInline.LineBreak -> append("{\"br\":true}")
        is StoneInline.Attachment -> {
            append("{\"att\":")
            appendAttachment(inline.attachment)
            append('}')
        }
    }
}

private fun StringBuilder.appendAttachment(attachment: StoneAttachment) {
    append("{\"kind\":")
    appendString(if (attachment.kind == StoneAttachment.Kind.VIEW) "view" else "image")
    append(",\"id\":")
    appendString(attachment.id)
    append(",\"w\":${attachment.width},\"h\":${attachment.height},\"align\":")
    appendString(if (attachment.alignment == StoneAttachment.Alignment.BASELINE) "baseline" else "center")
    append('}')
}
