package android.os.incremental;

parcelable IncrementalFileSystemControlParcel {
    ParcelFileDescriptor cmd;
    ParcelFileDescriptor pendingReads;
    ParcelFileDescriptor log;
    @nullable ParcelFileDescriptor blocksWritten;
}
