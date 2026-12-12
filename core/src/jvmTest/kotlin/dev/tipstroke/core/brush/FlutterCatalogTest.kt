package dev.tipstroke.core.brush

import dev.tipstroke.core.drawing.Graphite
import dev.tipstroke.core.model.BrushPreset
import java.io.File
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals

class FlutterCatalogTest {
    @Test
    fun flutterUsesTheNativeLibraryDefinitions() {
        val repository = generateSequence(File("").absoluteFile) { it.parentFile }
            .first { File(it, "flutter_lab/pubspec.yaml").isFile }
        val catalog = File(repository, "flutter_lab/assets/brushes/android_presets.json")
        val expected = BrushPreset.libraryBuiltIns.joinToString(",\n", "[\n", "\n]\n") {
            BrushPackage.encode(LibraryBrush(it))
        }
        if (System.getenv("TIPSTROKE_EXPORT_BRUSHES") == "1") catalog.writeText(expected)
        assertEquals(expected, catalog.readText())
        val templates = File(catalog.parentFile, "new_tip_templates.json")
        val blanks = listOf(BrushPreset.Blank, BrushPreset.BlankInk).joinToString(",\n", "[\n", "\n]\n") {
            BrushPackage.encode(LibraryBrush(it))
        }
        if (System.getenv("TIPSTROKE_EXPORT_BRUSHES") == "1") templates.writeText(blanks)
        assertEquals(blanks, templates.readText())
    }

    @Test
    fun sharedPencilUsesNativePaperGrain() {
        val repository = generateSequence(File("").absoluteFile) { it.parentFile }
            .first { File(it, "flutter_lab/pubspec.yaml").isFile }
        val destination = File(repository, "flutter_lab/lib/native_graphite_grain.g.dart")
        val grain = Graphite.grain()
        val pixels = ByteArray(grain.width * grain.height) { grain.coverage(it).toByte() }
        val encoded = Base64.getEncoder().encodeToString(pixels).chunked(96)
        // Keep the texture synchronous for input, replay and offline exports.
        val expected = buildString {
            appendLine("// Generated from Graphite.grain() by FlutterCatalogTest.")
            appendLine("import 'dart:convert';")
            appendLine("import 'dart:typed_data';")
            appendLine()
            appendLine("final Uint8List nativeGraphiteGrain = base64Decode(")
            for (line in encoded) appendLine("  '$line'")
            appendLine(");")
        }
        if (System.getenv("TIPSTROKE_EXPORT_BRUSHES") == "1") destination.writeText(expected)
        assertEquals(expected, destination.readText())
    }

    @Test
    fun nativeReadsFlutterCustomShapeAndGrain() {
        val repository = generateSequence(File("").absoluteFile) { it.parentFile }
            .first { File(it, "flutter_lab/pubspec.yaml").isFile }
        val pack = BrushCollection.decodeImport(File(repository, "flutter_lab/test/fixtures/flutter_custom.tipbrushpack").readText())
        assertEquals("My screen tones", pack.group)
        val tip = pack.brushes.single().preset
        assertEquals("custom-split", tip.id.value)
        assertEquals(.5f, tip.opacity)
        assertEquals(.4f, tip.stabilization)
        val stamp = requireNotNull(tip.stamp)
        assertEquals(255, stamp.shapeTexture!!.coverage(0, 0))
        assertEquals(0, stamp.shapeTexture!!.coverage(1, 0))
        assertEquals(255, stamp.grainTexture!!.coverage(0, 0))
        assertEquals(0, stamp.grainTexture!!.coverage(0, 3))
    }
}
