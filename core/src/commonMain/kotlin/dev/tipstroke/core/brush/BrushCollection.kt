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
    /** Ownership and reset data belong only to the local library, never to an exchange file. */
    fun encodeLocal(brushes: List<LibraryBrush>): String {
        require(brushes.size <= 200 && brushes.distinctBy { it.preset.id }.size == brushes.size)
        return buildJsonArray {
            brushes.forEach { item ->
                add(buildJsonObject {
                    Json.parseToJsonElement(BrushPackage.encode(item)).jsonObject.forEach { (k, v) -> put(k, v) }
                    if (item.ownsDefault) put("ownsDefault", true)
                    item.resetPreset?.takeIf { it != item.preset }?.let {
                        require(it.id == item.preset.id)
                        put("resetPreset", Json.parseToJsonElement(BrushPackage.encode(LibraryBrush(it))))
                    }
                })
            }
        }.toString().also { require(it.encodeToByteArray().size <= MAX_BYTES) }
    }

    fun decodeLocal(text: String): List<LibraryBrush> {
        require(text.encodeToByteArray().size <= MAX_BYTES)
        val array = Json.parseToJsonElement(text).jsonArray
        require(array.size <= 200)
        return array.map { element ->
            val entry = element.jsonObject
            val tip = BrushPackage.decode(JsonObject(entry - "resetPreset" - "ownsDefault").toString())
            val baseline = entry["resetPreset"]?.let { BrushPackage.decode(it.toString()).preset }
            require(baseline == null || tip.preset.id == baseline.id)
            tip.copy(resetPreset = baseline, ownsDefault = entry["ownsDefault"]?.jsonPrimitive?.boolean == true)
        }.also { require(it.distinctBy { tip -> tip.preset.id }.size == it.size) }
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
