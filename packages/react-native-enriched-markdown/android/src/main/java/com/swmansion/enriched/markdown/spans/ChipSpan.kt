package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.net.Uri
import android.text.Spanned
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.ReplacementSpan
import android.widget.TextView
import androidx.core.graphics.withClip
import com.swmansion.enriched.markdown.renderer.BlockStyle
import com.swmansion.enriched.markdown.styles.InlineChipConfig
import com.swmansion.enriched.markdown.utils.text.ImageCache
import com.swmansion.enriched.markdown.utils.text.ImageDownloader
import com.swmansion.enriched.markdown.utils.text.LocalImageLoader
import com.swmansion.enriched.markdown.utils.text.extensions.applyBlockStyleFont
import java.lang.ref.WeakReference
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * An inline chip drawn in place of a link: a pill carrying a small avatar (or a
 * glyph while there is none) and the label, sized to the surrounding font and
 * sitting on its baseline. The span covers the label text itself, so copy and
 * accessibility read the label. A `LinkSpan` on the same range keeps the tap.
 *
 * A local (`file://`, asset) avatar is decoded when the span is built, so it is
 * in place for the first draw. Remote avatars invalidate their owning text view
 * when they arrive; their fixed size does not require another layout pass.
 */
class ChipSpan(
  private val context: Context,
  private val chip: InlineChipConfig,
  blockStyle: BlockStyle,
) : ReplacementSpan() {
  private val density = context.resources.displayMetrics.density

  // Mirrors the app's MentionChip: 6dp lead, 14dp avatar, 6dp gap, 8dp trail,
  // a 200dp cap on the label, pill height = 1.25 * fontSize.
  private val padLeft = 6f * density
  private val padRight = 8f * density
  private val gap = 6f * density
  private val avatarSize = 14f * density
  private val pillHeightFactor = 1.25f
  private val maxLabelWidth = 200f * density
  private val squircleRadius = 3f * density
  private val blockFontSize = blockStyle.fontSize

  private val labelPaint =
    TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
      textSize = blockStyle.fontSize
      applyBlockStyleFont(blockStyle, context)
      color = chip.color
    }
  private val label: CharSequence =
    TextUtils.ellipsize(chip.label, labelPaint, maxLabelWidth, TextUtils.TruncateAt.END)
  private val labelWidth = labelPaint.measureText(label, 0, label.length)
  private val chipWidth = (padLeft + avatarSize + gap + labelWidth + padRight).roundToInt()

  private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
  private val imagePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
  private var viewRef: WeakReference<TextView>? = null

  companion object {
    fun registerInTextView(view: TextView) {
      val text = view.text as? Spanned ?: return
      text.getSpans(0, text.length, ChipSpan::class.java).forEach {
        it.viewRef = WeakReference(view)
      }
    }
  }
  private val glyphPaint =
    Paint(Paint.ANTI_ALIAS_FLAG).apply {
      textSize = 10f * density
      typeface = Typeface.DEFAULT_BOLD
      textAlign = Paint.Align.CENTER
      color = chip.glyphColor
    }

  @Volatile
  private var avatar: Bitmap? = null

  init {
    if (chip.imageUri.isNotEmpty()) loadAvatar()
  }

  private fun loadAvatar() {
    val scheme = Uri.parse(chip.imageUri).scheme?.lowercase()
    if (scheme == "http" || scheme == "https") {
      ImageDownloader.download(context, chip.imageUri) { bitmap ->
        avatar = bitmap
        viewRef?.get()?.postInvalidate()
      }
    } else {
      val cached = ImageCache.getOriginal(chip.imageUri)
      val bitmap = cached ?: LocalImageLoader.load(context, chip.imageUri)
      if (bitmap != null) {
        if (cached == null) ImageCache.putOriginal(chip.imageUri, bitmap)
        avatar = bitmap
      }
    }
  }

  // The chip keeps the line's own metrics: it overhangs the text by padV above
  // and below, which the line spacing absorbs, so a chip never changes a line's
  // height and the measured height matches the rendered one.
  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int = chipWidth

  override fun draw(
    canvas: Canvas,
    text: CharSequence?,
    start: Int,
    end: Int,
    x: Float,
    top: Int,
    y: Int,
    bottom: Int,
    paint: Paint,
  ) {
    val metrics = labelPaint.fontMetrics
    val glyphHeight = metrics.descent - metrics.ascent
    val pillHeight = max(blockFontSize * pillHeightFactor, avatarSize + 2f * density)
    val padV = max(0f, (pillHeight - glyphHeight) / 2f)
    val chipTop = y + metrics.ascent - padV
    val chipBottom = y + metrics.descent + padV
    val height = chipBottom - chipTop

    // The pill. A room or group chip keeps a tighter corner, concentric with
    // its squircle avatar; a person's chip is a full pill.
    val pill = RectF(x, chipTop, x + chipWidth, chipBottom)
    val pillRadius = if (chip.isSquircle) squircleRadius + padLeft / 2f else height / 2f
    fillPaint.color = chip.backgroundColor
    canvas.drawRoundRect(pill, pillRadius, pillRadius, fillPaint)

    // The avatar, or a glyph on a tinted disc until (or instead of) one.
    val avatarLeft = x + padLeft
    val avatarTop = chipTop + (height - avatarSize) / 2f
    val avatarRect = RectF(avatarLeft, avatarTop, avatarLeft + avatarSize, avatarTop + avatarSize)
    val clip =
      Path().apply {
        if (chip.isSquircle) {
          addRoundRect(avatarRect, squircleRadius, squircleRadius, Path.Direction.CW)
        } else {
          addOval(avatarRect, Path.Direction.CW)
        }
      }
    canvas.withClip(clip) {
      val bitmap = avatar
      if (bitmap != null) {
        // Aspect fill: scale the shorter side to the avatar and centre.
        val scale = max(avatarSize / max(bitmap.width, 1), avatarSize / max(bitmap.height, 1))
        val drawnWidth = bitmap.width * scale
        val drawnHeight = bitmap.height * scale
        val dst =
          RectF(
            avatarRect.centerX() - drawnWidth / 2f,
            avatarRect.centerY() - drawnHeight / 2f,
            avatarRect.centerX() + drawnWidth / 2f,
            avatarRect.centerY() + drawnHeight / 2f,
          )
        drawBitmap(bitmap, Rect(0, 0, bitmap.width, bitmap.height), dst, imagePaint)
      } else {
        fillPaint.color = chip.avatarBackgroundColor
        drawRect(avatarRect, fillPaint)
        if (chip.glyphText.isNotEmpty()) {
          val glyphMetrics = glyphPaint.fontMetrics
          val glyphBaseline = avatarRect.centerY() - (glyphMetrics.ascent + glyphMetrics.descent) / 2f
          drawText(chip.glyphText, avatarRect.centerX(), glyphBaseline, glyphPaint)
        }
      }
    }

    // The label shares the line's baseline.
    canvas.drawText(label, 0, label.length, avatarLeft + avatarSize + gap, y.toFloat(), labelPaint)
  }
}
