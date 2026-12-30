package dev.tipstroke.media;

import java.io.DataInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;

/** One write per destination. A picker URI may belong to the user, so never
 * remove or silently rewrite it, including when a provider returns stale data. */
final class VerifiedDocument {
    interface Destination {
        OutputStream write() throws IOException;
        InputStream read() throws IOException;
        default void sync(OutputStream out) throws IOException {}
        // Some providers don't implement the optional OpenableColumns.SIZE.
        default long size() throws IOException { return -1; }
    }

    interface Pending extends Destination {
        void publish() throws IOException;
        void discardPending();
    }

    static void checkSource(File source, long expected) throws IOException {
        if (expected <= 0 || !source.isFile() || source.length() != expected) {
            throw new IOException("Missing or changed export.");
        }
    }

    static long copy(File source, long expected, Destination destination)
            throws IOException, InterruptedException {
        write(source, expected, destination);
        return verifyStable(source, expected, destination, false);
    }

    // Only for a fresh, privately staged MediaStore entry. Its indexed size
    // can remain zero until publication. Inspect the actual bytes first.
    static void savePending(File source, long expected, Pending destination)
            throws IOException, InterruptedException {
        try {
            write(source, expected, destination);
            compare(source, expected, destination);
            destination.publish();
        } catch (IOException | RuntimeException failure) {
            destination.discardPending();
            throw failure;
        }
        verifyStable(source, expected, destination, true);
    }

    static void write(File source, long expected, Destination destination) throws IOException {
        checkSource(source, expected);
        try (OutputStream out = destination.write()) {
            if (out == null || Files.copy(source.toPath(), out) != expected) {
                throw new IOException("Incomplete export.");
            }
            out.flush();
            destination.sync(out);
        }
    }

    // A provider can serve the just-written stream before a delayed close
    // truncates or replaces it. Require two consecutive fresh, matching opens.
    // All I/O and backoff happen on the media worker.
    private static long verifyStable(File source, long expected, Destination destination,
            boolean requirePublishedSize)
            throws IOException, InterruptedException {
        int matches = 0;
        for (int attempt = 0; attempt < 5; attempt++) {
            if (attempt > 0) Thread.sleep(matches > 0 ? 500L * matches : 160L * attempt);
            try {
                compare(source, expected, destination);
                long size = destination.size();
                boolean conflict = size >= 0 && size != expected;
                if (requirePublishedSize && (conflict || size < 0)) {
                    throw new IOException("The provider reports an incomplete document.");
                }
                // SAF's optional indexed size can lag indefinitely. If it
                // contradicts the bytes, require a third, delayed, exact
                // reopen through EOF and return the discrepancy to the UI.
                if (++matches >= (conflict ? 3 : 2)) return size;
            } catch (IOException failure) {
                matches = 0;
                if (attempt == 4) throw failure;
            }
        }
        throw new IOException("Could not confirm a stable saved copy.");
    }

    private static void compare(File source, long expected, Destination destination)
            throws IOException {
        try (InputStream saved = destination.read();
             InputStream original = Files.newInputStream(source.toPath())) {
            if (saved == null) throw new IOException("No readable copy.");
            DataInputStream input = new DataInputStream(saved);
            byte[] block = new byte[16384];
            byte[] copy = new byte[block.length];
            long count = 0;
            for (int n; (n = original.read(block)) != -1;) {
                try {
                    input.readFully(copy, 0, n);
                } catch (java.io.EOFException truncated) {
                    throw new IOException("The saved file is empty or truncated.", truncated);
                }
                for (int i = 0; i < n; i++) {
                    if (copy[i] != block[i]) {
                        throw new IOException("Different or incomplete copy.");
                    }
                }
                count += n;
            }
            if (count != expected || input.read() != -1) {
                throw new IOException("Unexpected copy length.");
            }
        }
    }
}
