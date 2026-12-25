package dev.tipstroke.media;

import static org.junit.Assert.*;

import java.io.*;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.Random;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

public class VerifiedDocumentTest {
    @Rule public TemporaryFolder temp = new TemporaryFolder();

    static class Provider implements VerifiedDocument.Destination {
        byte[] published;
        int writes, reads;
        boolean closed;

        public OutputStream write() {
            writes++;
            return new ByteArrayOutputStream() {
                @Override public void close() {
                    if (published == null) published = toByteArray();
                    closed = true;
                }
            };
        }

        public InputStream read() {
            assertTrue(closed);
            reads++;
            return new ByteArrayInputStream(published);
        }
    }

    @Test public void fullSizeDocumentSurvivesDelayedPublication() throws Exception {
        byte[] report = new byte[3442935];
        new Random(123).nextBytes(report);
        File source = temp.newFile();
        Files.write(source.toPath(), report);
        Provider provider = new Provider() {
            @Override public InputStream read() {
                InputStream bytes = super.read();
                return reads == 1 ? new ByteArrayInputStream(new byte[0]) : bytes;
            }
        };
        VerifiedDocument.copy(source, report.length, provider);
        assertEquals(1, provider.writes);
        assertEquals(2, provider.reads);
        assertArrayEquals(report, provider.published);
    }

    @Test public void replaceLongerFileAndReopenFromDisk() throws Exception {
        File source = temp.newFile();
        File target = temp.newFile();
        Files.write(source.toPath(), new byte[]{12, 34, 56});
        Files.write(target.toPath(), new byte[2048]);
        VerifiedDocument.copy(source, 3, new VerifiedDocument.Destination() {
            public OutputStream write() throws IOException { return new FileOutputStream(target); }
            public InputStream read() throws IOException { return new FileInputStream(target); }
        });
        assertArrayEquals(Files.readAllBytes(source.toPath()), Files.readAllBytes(target.toPath()));
    }

    @Test public void successfulWriteCanStillPublishBadBytes() throws Exception {
        byte[] report = {1, 2, 3};
        File source = temp.newFile();
        Files.write(source.toPath(), report);
        for (byte[] bad : Arrays.asList(new byte[0], new byte[]{1, 2},
                new byte[]{1, 2, 4}, new byte[]{1, 2, 3, 4})) {
            Provider provider = new Provider();
            provider.published = bad;
            assertThrows(IOException.class, () -> VerifiedDocument.copy(source, 3, provider));
            assertEquals(1, provider.writes);
            assertArrayEquals(report, Files.readAllBytes(source.toPath()));
        }
    }

    @Test public void changedSourceDoesNotOpenDestination() throws Exception {
        File source = temp.newFile();
        Provider provider = new Provider();
        assertThrows(IOException.class, () -> VerifiedDocument.copy(source, 100, provider));
        assertThrows(IOException.class, () -> VerifiedDocument.copy(source, 0, provider));
        assertEquals(0, provider.writes);
    }
}
