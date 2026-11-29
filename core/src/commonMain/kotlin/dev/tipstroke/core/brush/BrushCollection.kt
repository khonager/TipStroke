package dev.tipstroke.core.brush

import kotlinx.serialization.json.*

/** The existing Android library/pack formats, exposed without Android streams or JSON classes. */
object BrushCollection {
    const val MAX_BYTES = 32 * 1024 * 1024
    fun encode(brushes: List<LibraryBrush>): String {
        require(brushes.size <= 200 && brushes.map { it.preset.id }.distinct().size == brushes.size)
        return brushes.joinToString(prefix = "[", postfix = "]") { BrushPackage.encode(it) }
            .also { require(it.encodeToByteArray().size <= MAX_BYTES) }
    }
    fun encodePack(name: String, tips: List<LibraryBrush>): String {
        require(name.isNotBlank() && name.length <= 80 && tips.isNotEmpty())
        val brushes = encode(tips)
        return """{"format":"tipstroke-brush-pack","version":1,"name":${JsonPrimitive(name)},"brushes":$brushes}"""
            .also { require(it.encodeToByteArray().size <= MAX_BYTES) }
    }
    data class Import(val group: String?, val brushes: List<LibraryBrush>)

    fun decode(text: String): List<LibraryBrush> = decodeImport(text).brushes

    fun decodeImport(text: String): Import {
        require(text.encodeToByteArray().size <= MAX_BYTES)
        val root = Json.parseToJsonElement(text)
        var group: String? = null
        val items = when (root) {
            is JsonArray -> root
            is JsonObject -> when (root["format"]?.jsonPrimitive?.content) {
                "tipstroke-brush" -> JsonArray(listOf(root))
                "tipstroke-brush-pack" -> {
                    require(root["version"]?.jsonPrimitive?.int == 1)
                    group = root["name"]?.jsonPrimitive?.content?.also { require(it.isNotBlank() && it.length <= 80) }
                    root.getValue("brushes").jsonArray
                }
                else -> error("Unsupported brush file")
            }
            else -> error("Invalid brush library")
        }
        require(items.size <= 200)
        require(group == null || items.isNotEmpty())
        val brushes = items.map { BrushPackage.decode(it.toString()) }.also {
            require(it.map { brush -> brush.preset.id }.distinct().size == it.size)
        }
        return Import(group, brushes)
    }
}
