package com.swmansion.enriched.markdown.styles

import com.facebook.react.bridge.ReadableArray
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.bridge.ReadableType

/**
 * A link that renders as an inline chip (an avatar or glyph beside a label)
 * instead of styled text. Populated from the JS `inlineChips` prop, keyed by
 * the link's exact href, and consumed by LinkRenderer. Colors arrive as
 * processed ints from the JS wrapper.
 */
data class InlineChipConfig(
  val href: String,
  val label: String,
  val imageUri: String,
  val glyphText: String,
  val shape: String,
  val color: Int,
  val backgroundColor: Int,
  val avatarBackgroundColor: Int,
  val glyphColor: Int,
) {
  val isSquircle: Boolean get() = shape == "squircle"

  companion object {
    fun parseList(array: ReadableArray?): List<InlineChipConfig> =
      (0 until (array?.size() ?: 0)).mapNotNull { index ->
        array?.getMap(index)?.let { fromReadableMap(it) }
      }

    fun fromReadableMap(map: ReadableMap): InlineChipConfig? {
      val href = map.getString("href")?.takeIf { it.isNotEmpty() } ?: return null
      return InlineChipConfig(
        href = href,
        label = map.getString("label") ?: "",
        imageUri = map.getString("imageUri") ?: "",
        glyphText = map.getString("glyphText") ?: "",
        shape = map.getString("shape") ?: "circle",
        color = readColor(map, "color"),
        backgroundColor = readColor(map, "backgroundColor"),
        avatarBackgroundColor = readColor(map, "avatarBackgroundColor"),
        glyphColor = readColor(map, "glyphColor"),
      )
    }

    // A processed color is an ARGB int; it may cross the bridge as a double.
    private fun readColor(
      map: ReadableMap,
      key: String,
    ): Int {
      if (!map.hasKey(key) || map.isNull(key) || map.getType(key) != ReadableType.Number) return 0
      return map.getDouble(key).toLong().toInt()
    }
  }
}
