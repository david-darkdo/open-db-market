export type UploadState =
  | 'queued'
  | 'validating'
  | 'normalizing'
  | 'uploading'
  | 'processing'
  | 'completed'
  | 'uploaded'
  | 'selected'
  | 'failed'
  | 'error'
  | 'cancelled';

export type FileUploadStatus = {
  state: UploadState;
  message?: string;
  progress?: number;
};

export type UploadReporter = (file: File, status: FileUploadStatus) => void;

/** Selection identity only; retries in later batches remain possible. */
export function selectionKey(file: File) {
  return JSON.stringify([file.name, file.size, file.type, file.lastModified]);
}

/** Generates safe client preview URL where browser supports native decoding, or null for non-native. */
export function createSafePreview(file: File): string | null {
  const isBrowserNativelyRenderable =
    ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif', 'image/svg+xml'].includes(file.type.toLowerCase()) ||
    /\.(jpg|jpeg|jfif|png|webp|gif|avif|svg)$/i.test(file.name);
  if (isBrowserNativelyRenderable && typeof URL !== 'undefined' && typeof URL.createObjectURL === 'function') {
    try {
      return URL.createObjectURL(file);
    } catch {
      return null;
    }
  }
  return null;
}

/**
 * A failed file never discards successful uploads or prevents the remaining files.
 * Serializes files with per-file recovery as defined in application rules.
 * Supports optional bounded concurrency when explicitly configured.
 */
export async function runUploadBatch(
  files: File[],
  upload: (file: File, progress: (value: number) => void) => Promise<unknown>,
  report: UploadReporter,
  errorMessage: (error: unknown) => string,
  options?: { concurrency?: number; signal?: AbortSignal }
): Promise<number> {
  const concurrency = options?.concurrency ?? 1;
  let successful = 0;
  let nextIndex = 0;

  async function worker() {
    while (nextIndex < files.length) {
      if (options?.signal?.aborted) break;
      const index = nextIndex++;
      const file = files[index];
      if (!file) break;

      if (options?.signal?.aborted) {
        report(file, { state: 'error', message: 'Upload cancelled.' });
        break;
      }

      report(file, { state: 'uploading', progress: 0 });
      try {
        await upload(file, progress => report(file, { state: 'uploading', progress }));
        successful++;
        report(file, { state: 'uploaded' });
      } catch (error) {
        report(file, { state: 'error', message: errorMessage(error) });
      }
    }
  }

  const workers = Array.from({ length: Math.min(concurrency, files.length) }, () => worker());
  await Promise.all(workers);
  return successful;
}
