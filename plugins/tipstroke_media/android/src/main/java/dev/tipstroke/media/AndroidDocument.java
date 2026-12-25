package dev.tipstroke.media;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.Environment;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;

import java.io.File;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/** Run on the export worker. Own only rows inserted here, never picker URIs. */
class AndroidDocument implements VerifiedDocument.Destination {
    final ContentResolver resolver;
    final Uri uri;

    AndroidDocument(ContentResolver resolver, Uri uri) {
        this.resolver = resolver;
        this.uri = uri;
    }

    @Override public OutputStream write() throws IOException {
        ParcelFileDescriptor fd = resolver.openFileDescriptor(uri, "wt");
        if (fd == null) throw new IOException("Cannot open document for writing.");
        return new ParcelFileDescriptor.AutoCloseOutputStream(fd);
    }

    @Override public void sync(OutputStream stream) throws IOException {
        FileDescriptor fd = ((FileOutputStream) stream).getFD();
        try {
            // Remote providers can return pipes. Sync regular files only.
            if (OsConstants.S_ISREG(Os.fstat(fd).st_mode)) fd.sync();
        } catch (ErrnoException failure) {
            throw new IOException("Cannot inspect the export descriptor.", failure);
        }
    }

    @Override public InputStream read() throws IOException {
        return resolver.openInputStream(uri);
    }

    @Override public long size() throws IOException {
        try (Cursor cursor = resolver.query(uri, new String[]{OpenableColumns.SIZE}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && cursor.getColumnCount() > 0 && !cursor.isNull(0)) {
                return cursor.getLong(0);
            }
        } catch (IllegalArgumentException | UnsupportedOperationException ignored) {
            // A document provider can omit the optional size column.
        }
        return -1;
    }

    static final class Download extends AndroidDocument implements VerifiedDocument.Pending {
        private boolean published;
        Download(ContentResolver resolver, Uri uri) { super(resolver, uri); }

        @Override public void publish() throws IOException {
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.IS_PENDING, 0);
            if (resolver.update(uri, values, null, null) != 1) {
                throw new IOException("Cannot publish the download.");
            }
            published = true;
        }

        @Override public void discardPending() {
            if (published) return;
            try {
                resolver.delete(uri, MediaStore.MediaColumns.IS_PENDING + "=1", null);
            } catch (RuntimeException ignored) {
                // Never retry against an unqualified destination.
            }
        }

        @Override public long size() throws IOException {
            long value = super.size();
            if (value < 0) throw new IOException("Download size unavailable.");
            return value;
        }

        String name() throws IOException {
            try (Cursor cursor = resolver.query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
                if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) return cursor.getString(0);
            }
            throw new IOException("Download name unavailable.");
        }
    }

    static Download download(ContentResolver resolver, File source,
            String name, String mime, long expected) throws IOException, InterruptedException {
        VerifiedDocument.checkSource(source, expected);
        if (name == null || name.isEmpty() || !name.equals(new File(name).getName())
                || name.contains("\\") || name.equals(".") || name.equals("..")) {
            throw new IOException("Invalid document name.");
        }
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/TipStroke");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri row = resolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values);
        if (row == null) throw new IOException("Cannot create a download.");
        Download target = new Download(resolver, row);
        VerifiedDocument.savePending(source, expected, target);
        return target;
    }
}
