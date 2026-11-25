// Holds product media files selected directly from the bottom navigation Create (+) native picker
// before the ListingWizard mounts on /sell?new=true.
let pendingProductMediaFiles: File[] = [];
const listeners = new Set<() => void>();

export function setPendingProductMediaFiles(files: File[]) {
  pendingProductMediaFiles = files;
  listeners.forEach(l => l());
}

export function consumePendingProductMediaFiles(): File[] {
  const out = pendingProductMediaFiles;
  pendingProductMediaFiles = [];
  return out;
}

export function peekPendingProductMediaFiles(): File[] {
  return pendingProductMediaFiles;
}

export function subscribePendingProductMediaFiles(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
