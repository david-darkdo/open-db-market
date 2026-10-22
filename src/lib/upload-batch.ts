export type FileUploadStatus = { state: 'queued' | 'uploading' | 'uploaded' | 'selected' | 'error'; message?: string; progress?: number };
export type UploadReporter = (file: File, status: FileUploadStatus) => void;

/** Selection identity only; retries in later batches remain possible. */
export function selectionKey(file: File) {
  return JSON.stringify([file.name, file.size, file.type, file.lastModified]);
}

/** A failed file never discards successful uploads or prevents the remaining files. */
export async function runUploadBatch(files: File[], upload: (file: File, progress: (value: number) => void) => Promise<unknown>, report: UploadReporter, errorMessage: (error: unknown) => string) {
  let successful = 0;
  for (const file of files) {
    report(file, { state: 'uploading', progress: 0 });
    try {
      await upload(file, progress => report(file, { state: 'uploading', progress }));
      successful++;
      report(file, { state: 'uploaded' });
    } catch (error) {
      report(file, { state: 'error', message: errorMessage(error) });
    }
  }
  return successful;
}