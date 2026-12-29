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

export type BatchProgressInfo = {
  total: number;
  completed: number;
  failed: number;
  inProgress: number;
  percent: number;
};

/** Selection identity only; retries in later batches remain possible. */
export function selectionKey(file: File) {
  return JSON.stringify([file.name, file.size, file.type, file.lastModified]);
}

/** Generates safe client preview URL where browser supports native decoding, or null for non-native. */
export function createSafePreview(file: File): string | null {
  const mime = file.type.toLowerCase();
  const isBrowserNativelyRenderable =
    ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif', 'image/svg+xml', 'video/mp4', 'video/webm', 'video/quicktime'].includes(mime) ||
    /\.(jpg|jpeg|jfif|png|webp|gif|avif|svg|mp4|webm|mov)$/i.test(file.name);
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
 * Supports configurable bounded concurrency, overall batch progress, and cancellation signal.
 */
export async function runUploadBatch(
  files: File[],
  upload: (file: File, progress: (value: number) => void) => Promise<unknown>,
  report: UploadReporter,
  errorMessage: (error: unknown) => string,
  options?: {
    concurrency?: number;
    signal?: AbortSignal;
    onBatchProgress?: (info: BatchProgressInfo) => void;
  }
): Promise<number> {
  const concurrency = options?.concurrency ?? 1;
  const total = files.length;
  let successful = 0;
  let failed = 0;
  let inProgress = 0;
  let nextIndex = 0;

  const updateBatch = () => {
    if (!options?.onBatchProgress) return;
    const completed = successful + failed;
    const percent = total > 0 ? Math.round((completed / total) * 100) : 100;
    options.onBatchProgress({
      total,
      completed: successful,
      failed,
      inProgress,
      percent,
    });
  };

  async function worker() {
    while (nextIndex < files.length) {
      if (options?.signal?.aborted) break;
      const index = nextIndex++;
      const file = files[index];
      if (!file) break;

      if (options?.signal?.aborted) {
        report(file, { state: 'error', message: 'Upload cancelled.' });
        failed++;
        updateBatch();
        break;
      }

      inProgress++;
      report(file, { state: 'uploading', progress: 0 });
      updateBatch();

      try {
        await upload(file, progress => {
          report(file, { state: 'uploading', progress });
        });
        successful++;
        inProgress = Math.max(0, inProgress - 1);
        report(file, { state: 'uploaded' });
        updateBatch();
      } catch (error) {
        failed++;
        inProgress = Math.max(0, inProgress - 1);
        report(file, { state: 'error', message: errorMessage(error) });
        updateBatch();
      }
    }
  }

  const workers = Array.from({ length: Math.min(concurrency, files.length) }, () => worker());
  await Promise.all(workers);
  return successful;
}
