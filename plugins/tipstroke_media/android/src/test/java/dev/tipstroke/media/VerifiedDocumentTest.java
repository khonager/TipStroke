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
        assertEquals(3, provider.reads);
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

    @Test public void laterTruncationAfterACompleteFirstReadIsNotSuccess() throws Exception {
        File source = temp.newFile();
        byte[] report = new byte[867518];
        new Random(456).nextBytes(report);
        Files.write(source.toPath(), report);
        Provider provider = new Provider() {
            @Override public InputStream read() {
                InputStream first = super.read();
                if (reads == 1) published = new byte[0];
                return first;
            }
        };
        assertThrows(IOException.class,
                () -> VerifiedDocument.copy(source, report.length, provider));
        assertEquals(1, provider.writes);
        assertArrayEquals(report, Files.readAllBytes(source.toPath()));
    }

    @Test public void pickerStreamOutranksPersistentlyStaleSizeOnlyAfterRechecks() throws Exception {
        File source = temp.newFile();
        byte[] png = new byte[173119];
        new Random(4).nextBytes(png);
        Files.write(source.toPath(), png);
        for (long size : new long[]{0, 7, png.length + 1L}) {
            Provider provider = new Provider() {
                @Override public long size() { return size; }
            };
            VerifiedDocument.copy(source, png.length, provider);
            assertEquals(1, provider.writes);
            assertEquals(3, provider.reads);
            assertArrayEquals(png, provider.published);
        }
    }

    @Test public void emptyPickerStreamWithZeroSizeNeverSucceeds() throws Exception {
        File source = temp.newFile();
        Files.write(source.toPath(), new byte[]{1, 2, 3});
        Provider empty = new Provider() {
            @Override public long size() { return 0; }
        };
        empty.published = new byte[0];
        assertThrows(IOException.class, () -> VerifiedDocument.copy(source, 3, empty));
        assertEquals(1, empty.writes);
        assertEquals(5, empty.reads);
    }

    @Test public void stalePickerSizeDoesNotHideDelayedCorruptionOrPermissionLoss() throws Exception {
        File source = temp.newFile();
        Files.write(source.toPath(), new byte[]{1, 2, 3});
        Provider damaged = new Provider() {
            @Override public long size() { return 0; }
            @Override public InputStream read() {
                InputStream bytes = super.read();
                if (reads == 2) published = new byte[]{1, 2, 4};
                return bytes;
            }
        };
        assertThrows(IOException.class, () -> VerifiedDocument.copy(source, 3, damaged));
        assertEquals(1, damaged.writes);
        Provider denied = new Provider() {
            @Override public long size() { return 0; }
            @Override public InputStream read() {
                if (reads == 1) throw new SecurityException("Read access revoked");
                return super.read();
            }
        };
        assertThrows(SecurityException.class, () -> VerifiedDocument.copy(source, 3, denied));
        assertEquals(1, denied.writes);
        assertArrayEquals(new byte[]{1, 2, 3}, Files.readAllBytes(source.toPath()));
    }

    static class Download extends Provider implements VerifiedDocument.Pending {
        boolean synced, visible, discarded;
        @Override public void sync(OutputStream out) throws IOException {
            assertFalse(closed);
            synced = true;
        }
        @Override public void publish() throws IOException {
            assertTrue(closed && synced);
            assertEquals(1, reads);
            visible = true;
        }
        @Override public long size() {
            assertTrue(visible);
            return published.length;
        }
        @Override public void discardPending() {
            assertFalse(visible);
            discarded = true;
        }
    }

    @Test public void downloadChecksPendingBytesAndReopensAfterPublication() throws Exception {
        File report = temp.newFile();
        Files.write(report.toPath(), new byte[563772]);
        Download target = new Download();
        VerifiedDocument.savePending(report, report.length(), target);
        assertTrue(target.visible);
        assertFalse(target.discarded);
        assertEquals(1, target.writes);
        assertEquals(3, target.reads);
    }

    @Test public void staleZeroSizeNeedsTwoConsecutiveConfirmations() throws Exception {
        File report = temp.newFile();
        Files.write(report.toPath(), new byte[]{1, 2, 3});
        Download target = new Download() {
            @Override public long size() {
                return reads == 2 ? 0 : super.size();
            }
        };
        VerifiedDocument.savePending(report, report.length(), target);
        assertEquals(4, target.reads);
        assertEquals(1, target.writes);
    }

    @Test public void damagedPendingDownloadNeverBecomesPublic() throws Exception {
        File report = temp.newFile();
        Files.write(report.toPath(), new byte[]{1, 2, 3});
        Download target = new Download();
        target.published = new byte[0];
        assertThrows(IOException.class, () -> VerifiedDocument.savePending(report, 3, target));
        assertFalse(target.visible);
        assertTrue(target.discarded);
        assertEquals(1, target.writes);
    }

    @Test public void failureAfterPublicationNeverDeletesOrRewritesTheFile() throws Exception {
        File report = temp.newFile();
        Files.write(report.toPath(), new byte[]{1, 2, 3});
        Download target = new Download() {
            @Override public void publish() throws IOException {
                super.publish();
                published = new byte[0];
            }
        };
        assertThrows(IOException.class, () -> VerifiedDocument.savePending(report, 3, target));
        assertTrue(target.visible);
        assertFalse(target.discarded);
        assertEquals(1, target.writes);
        assertArrayEquals(new byte[]{1, 2, 3}, Files.readAllBytes(report.toPath()));
    }

    @Test public void syncFailureAbortsBeforePublishAndStillCloses() throws Exception {
        File report = temp.newFile();
        Files.write(report.toPath(), new byte[]{1, 2, 3});
        Download target = new Download() {
            @Override public void sync(OutputStream out) throws IOException {
                throw new IOException("No space");
            }
        };
        assertThrows(IOException.class, () -> VerifiedDocument.savePending(report, 3, target));
        assertTrue(target.closed && target.discarded);
        assertFalse(target.visible);
        assertEquals(0, target.reads);
    }
}
