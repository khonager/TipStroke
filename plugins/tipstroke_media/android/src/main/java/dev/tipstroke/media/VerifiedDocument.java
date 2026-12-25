package dev.tipstroke.media;

import java.io.DataInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;

/** For small comparison exports. A successful close or URI alone does not prove
 * that the document provider committed the bytes. Never delete the chosen URI. */
final class VerifiedDocument {
    interface Destination {
        OutputStream write() throws IOException;
        InputStream read() throws IOException;
    }

    static void copy(File source, long expected, Destination destination)
            throws IOException, InterruptedException {
        if (expected <= 0 || source.length() != expected) {
            throw new IOException("Missing or changed export.");
        }
        try (OutputStream out = destination.write()) {
            if (out == null || Files.copy(source.toPath(), out) != expected) {
                throw new IOException("Incomplete export.");
            }
            out.flush();
        }
        // Some providers publish the new content asynchronously. Retry only
        // the read, never reopen for writing or trust stale SIZE metadata.
        for (int attempt = 0; ; attempt++) {
            try (InputStream saved = destination.read();
                 InputStream original = Files.newInputStream(source.toPath())) {
                if (saved == null) throw new IOException("No readable copy.");
                DataInputStream input = new DataInputStream(saved);
                byte[] block = new byte[16384];
                byte[] copy = new byte[block.length];
                long count = 0;
                for (int n; (n = original.read(block)) != -1;) {
                    input.readFully(copy, 0, n);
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
                return;
            } catch (IOException failure) {
                if (attempt == 2) throw failure;
                Thread.sleep(attempt == 0 ? 120 : 400);
            }
        }
    }
}
