package dev.tipstroke.media;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.provider.MediaStore;

import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;

import java.io.DataInputStream;
import java.io.File;
import java.nio.file.Files;
import java.util.Random;
import java.util.UUID;

import static org.junit.Assert.*;

public class AndroidDocumentTest {
    @Test public void sameNameDownloadsStayPublished() throws Exception {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        ContentResolver resolver = context.getContentResolver();
        String id = UUID.randomUUID().toString();
        String name = "TipStroke-" + id + ".json";
        File source = File.createTempFile("export-", ".json", context.getCacheDir());
        byte[] original = new byte[3_400_013];
        byte[] replacement = new byte[32_781];
        Random data = new Random(42);
        data.nextBytes(original);
        data.nextBytes(replacement);
        AndroidDocument.Download first = null, second = null;
        try {
            Files.write(source.toPath(), original);
            first = AndroidDocument.download(resolver, source, name, "application/json", original.length);
            Files.write(source.toPath(), replacement);
            second = AndroidDocument.download(resolver, source, name, "application/json", replacement.length);

            assertNotEquals(first.uri, second.uri);
            // Even late cleanup of a pending write must leave the published file intact.
            first.discardPending();
            Thread.sleep(1500);
            assertTrue(first.name().contains(id));
            assertTrue(second.name().contains(id));
            assertNotEquals(first.name(), second.name());
            assertPublished(first, original);
            assertPublished(second, replacement);
        } finally {
            Files.deleteIfExists(source.toPath());
            if (second != null) resolver.delete(second.uri, null, null);
            if (first != null) resolver.delete(first.uri, null, null);
        }
    }

    private static void assertPublished(AndroidDocument.Download saved, byte[] expected) throws Exception {
        try (Cursor row = saved.resolver.query(saved.uri,
                new String[]{MediaStore.MediaColumns.IS_PENDING}, null, null, null)) {
            assertNotNull(row);
            assertTrue(row.moveToFirst());
            assertEquals(0, row.getInt(0));
        }
        assertEquals(expected.length, saved.size());
        byte[] actual = new byte[expected.length];
        try (DataInputStream in = new DataInputStream(saved.read())) {
            in.readFully(actual);
            assertEquals(-1, in.read());
        }
        assertArrayEquals(expected, actual);
    }
}
