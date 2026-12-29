import { useEffect, useId, useRef, useState, type DragEvent } from 'react';
import { AlertCircle, CheckCircle2, FileImage, FolderOpen, Images, Loader2, Upload, UploadCloud } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';
import { createSafePreview, selectionKey, type FileUploadStatus, type UploadReporter } from '@/lib/upload-batch';

type Entry = { file: File; status: FileUploadStatus; previewUrl?: string | null };
type Props = {
  title: string;
  mobileTitle?: string;
  guidance: string;
  accept: string;
  albumAccept?: string;
  mobileMenu?: boolean;
  multiple?: boolean;
  disabled?: boolean;
  validate: (file: File) => string | null;
  onFiles: (files: File[], report: UploadReporter) => Promise<void> | void;
};

export function detectDragDropCapability(): boolean {
  if (typeof window === 'undefined') return true;
  if (typeof window.matchMedia === 'function') {
    const coarse = window.matchMedia('(pointer: coarse)');
    const noHover = window.matchMedia('(hover: none)');
    if (coarse?.matches || noHover?.matches) return false;
  }
  return true;
}

export function useSupportsDragDrop(): boolean {
  const [supportsDragDrop, setSupportsDragDrop] = useState<boolean>(() => detectDragDropCapability());

  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
    const coarseMql = window.matchMedia('(pointer: coarse)');
    const hoverMql = window.matchMedia('(hover: none)');
    const update = () => setSupportsDragDrop(!(coarseMql.matches || hoverMql.matches));
    update();
    if (typeof coarseMql.addEventListener === 'function') {
      coarseMql.addEventListener('change', update);
      hoverMql.addEventListener('change', update);
      return () => {
        coarseMql.removeEventListener('change', update);
        hoverMql.removeEventListener('change', update);
      };
    }
    return undefined;
  }, []);

  return supportsDragDrop;
}

export function FileDropzone({
  title,
  mobileTitle,
  guidance,
  accept,
  albumAccept = 'image/*,video/*',
  mobileMenu = false,
  multiple = false,
  disabled = false,
  validate,
  onFiles,
}: Props) {
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  const albumInput = useRef<HTMLInputElement>(null);
  const menuContainerRef = useRef<HTMLDivElement>(null);
  const locked = useRef(false);
  const depth = useRef(0);
  const [active, setActive] = useState(false);
  const [working, setWorking] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [entries, setEntries] = useState<Entry[]>([]);
  const [error, setError] = useState('');
  const supportsDragDrop = useSupportsDragDrop();
  const unavailable = disabled || working;

  useEffect(() => {
    if (!menuOpen) return;
    const onPointerDown = (event: MouseEvent | TouchEvent) => {
      if (menuContainerRef.current && !menuContainerRef.current.contains(event.target as Node)) {
        setMenuOpen(false);
      }
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setMenuOpen(false);
    };
    document.addEventListener('mousedown', onPointerDown);
    document.addEventListener('touchstart', onPointerDown);
    document.addEventListener('keydown', onKeyDown);
    return () => {
      document.removeEventListener('mousedown', onPointerDown);
      document.removeEventListener('touchstart', onPointerDown);
      document.removeEventListener('keydown', onKeyDown);
    };
  }, [menuOpen]);
  const report: UploadReporter = (file, status) => setEntries(items => {
    const index = items.findIndex(item => item.file === file);
    return items.map((item, i) => i === index ? { ...item, status } : item);
  });

  const select = async (files: File[]) => {
    if (disabled || locked.current || !files.length) return;
    setError('');
    if (!multiple && files.length > 1) { setError('Choose one file at a time.'); return; }
    locked.current = true;
    setWorking(true);
    const seen = new Set<string>();
    const accepted: File[] = [];
    const next: Entry[] = files.map(file => {
      const key = selectionKey(file);
      const duplicate = seen.has(key);
      seen.add(key);
      const bad = duplicate ? 'Duplicate selection skipped.' : validate(file) || (file.size === 0 ? 'The file is empty.' : null);
      if (!bad) accepted.push(file);
      return {
        file,
        previewUrl: createSafePreview(file),
        status: bad ? { state: 'error', message: bad } : { state: 'queued' }
      };
    });
    setEntries(next);
    try { if (accepted.length) await onFiles(accepted, report); }
    catch (failure) {
      const message = failure instanceof Error ? failure.message : 'Could not finish. Please try again.';
      setError(message);
      setEntries(items => items.map(item => item.status.state === 'queued' || item.status.state === 'uploading' ? { ...item, status: { state: 'error', message } } : item));
    }
    finally { locked.current = false; setWorking(false); }
  };
  const fileDrag = (event: DragEvent) => Array.from(event.dataTransfer.types).includes('Files');

  const resolvedMobileTitle = mobileTitle ?? title.replace(/^Drop (a |an )?/i, 'Tap to select ').replace(/\s+here$/i, '');

  return (
    <div className="space-y-3" aria-busy={working}>
      {supportsDragDrop ? (
        <div
          data-upload-mode="desktop-drag-drop"
          onDragEnter={event => { if (!fileDrag(event)) return; event.preventDefault(); depth.current++; if (!unavailable) setActive(true); }}
          onDragOver={event => { if (!fileDrag(event)) return; event.preventDefault(); event.dataTransfer.dropEffect = unavailable ? 'none' : 'copy'; }}
          onDragLeave={event => { if (!fileDrag(event)) return; event.preventDefault(); depth.current = Math.max(0, depth.current - 1); if (!depth.current) setActive(false); }}
          onDrop={event => { if (!fileDrag(event)) return; event.preventDefault(); event.stopPropagation(); depth.current = 0; setActive(false); if (!unavailable) void select(Array.from(event.dataTransfer.files)); }}
          className={cn('relative flex min-h-48 flex-col items-center justify-center gap-3 rounded-lg border-2 border-dashed bg-secondary/20 px-4 py-6 text-center transition-colors motion-reduce:transition-none', active ? 'border-primary bg-primary/10' : 'border-border', unavailable ? 'opacity-60' : 'hover:border-primary/60 hover:bg-secondary/40 focus-within:border-primary')}
        >
          <div className={cn('grid size-12 shrink-0 place-items-center rounded-lg border bg-card text-primary', active && 'border-primary')}>
            {working ? <Loader2 aria-hidden="true" className="size-6 animate-spin motion-reduce:animate-none" /> : <UploadCloud aria-hidden="true" className="size-6" />}
          </div>
          <div className="min-w-0 space-y-1">
            <h3 className="break-words text-sm font-bold">{active ? 'Drop to select' : title}</h3>
            <p id={`${id}-guidance`} className="text-xs leading-relaxed text-muted-foreground">{guidance}</p>
          </div>
          <Button type="button" variant="outline" size="sm" disabled={unavailable} aria-label={`Browse files for ${title}`} aria-describedby={`${id}-guidance`} onClick={() => input.current?.click()}>
            <FileImage aria-hidden="true" className="size-4" />{working ? 'Processing…' : 'Browse files'}
          </Button>
          <input ref={input} type="file" className="hidden" accept={accept} multiple={multiple} disabled={unavailable} aria-label={title} onChange={event => { const files = Array.from(event.target.files ?? []); event.target.value = ''; void select(files); }} />
        </div>
      ) : mobileMenu ? (
        <div ref={menuContainerRef} data-upload-mode="mobile-upload-menu" className="relative space-y-2">
          <Button
            type="button"
            size="lg"
            disabled={unavailable}
            aria-expanded={menuOpen}
            aria-haspopup="menu"
            aria-describedby={`${id}-guidance`}
            onClick={() => setMenuOpen(prev => !prev)}
            className="h-12 w-full rounded-xl font-display text-sm font-extrabold tracking-wider"
          >
            {working ? (
              <Loader2 aria-hidden="true" className="size-5 animate-spin motion-reduce:animate-none" />
            ) : (
              <Upload aria-hidden="true" className="size-5" />
            )}
            <span>{working ? 'PROCESSING…' : 'UPLOAD'}</span>
          </Button>
          {menuOpen && (
            <div
              role="menu"
              aria-label="Choose upload source"
              className="overflow-hidden rounded-xl border bg-popover text-popover-foreground shadow-lg"
            >
              <button
                type="button"
                role="menuitem"
                disabled={unavailable}
                onClick={() => {
                  setMenuOpen(false);
                  albumInput.current?.click();
                }}
                className="flex w-full items-center gap-3 px-4 py-3.5 text-left text-sm font-semibold transition-colors hover:bg-secondary focus-visible:bg-secondary focus-visible:outline-none"
              >
                <Images aria-hidden="true" className="size-5 shrink-0 text-primary" />
                <span>Upload from Album</span>
              </button>
              <div className="border-t" />
              <button
                type="button"
                role="menuitem"
                disabled={unavailable}
                onClick={() => {
                  setMenuOpen(false);
                  input.current?.click();
                }}
                className="flex w-full items-center gap-3 px-4 py-3.5 text-left text-sm font-semibold transition-colors hover:bg-secondary focus-visible:bg-secondary focus-visible:outline-none"
              >
                <FolderOpen aria-hidden="true" className="size-5 shrink-0 text-primary" />
                <span>Upload from Files</span>
              </button>
            </div>
          )}
          <p id={`${id}-guidance`} className="text-center text-xs leading-relaxed text-muted-foreground">
            {guidance}
          </p>
          <input
            ref={albumInput}
            type="file"
            className="hidden"
            accept={albumAccept}
            multiple={multiple}
            disabled={unavailable}
            aria-label="Upload from Album"
            onChange={event => {
              const files = Array.from(event.target.files ?? []);
              event.target.value = '';
              void select(files);
            }}
          />
          <input
            ref={input}
            type="file"
            className="hidden"
            accept={accept}
            multiple={multiple}
            disabled={unavailable}
            aria-label="Upload from Files"
            onChange={event => {
              const files = Array.from(event.target.files ?? []);
              event.target.value = '';
              void select(files);
            }}
          />
        </div>
      ) : (
        <div data-upload-mode="mobile-tap-select" className="space-y-1.5">
          <button
            type="button"
            disabled={unavailable}
            aria-label={`Browse files for ${title}`}
            aria-describedby={`${id}-guidance`}
            onClick={() => input.current?.click()}
            className={cn(
              'flex w-full items-center gap-3.5 rounded-xl border border-primary/30 bg-primary/10 px-4 py-3.5 text-left transition active:scale-[0.99]',
              unavailable ? 'opacity-60' : 'hover:border-primary hover:bg-primary/15 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
            )}
          >
            <div className="grid size-11 shrink-0 place-items-center rounded-lg border border-primary/25 bg-card text-primary shadow-xs">
              {working ? <Loader2 aria-hidden="true" className="size-5 animate-spin motion-reduce:animate-none" /> : <FileImage aria-hidden="true" className="size-5" />}
            </div>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-bold text-foreground">{working ? 'Processing…' : resolvedMobileTitle}</p>
              <p id={`${id}-guidance`} className="mt-0.5 text-xs leading-snug text-muted-foreground">{guidance}</p>
            </div>
          </button>
          <input ref={input} type="file" className="hidden" accept={accept} multiple={multiple} disabled={unavailable} aria-label={title} onChange={event => { const files = Array.from(event.target.files ?? []); event.target.value = ''; void select(files); }} />
        </div>
      )}
      {error && (
        <p role="alert" className="flex items-center gap-1.5 text-xs font-medium text-amber-800 dark:text-amber-300">
          <AlertCircle aria-hidden="true" className="size-3.5 shrink-0 text-primary" />
          <span>{error}</span>
        </p>
      )}
      {entries.length > 0 && (
        <ul aria-label="Selected files" className="divide-y rounded-lg border text-xs">
          {entries.map(({ file, status, previewUrl }, index) => (
            <li key={index} className="flex min-w-0 items-start gap-2.5 px-3 py-3">
              {status.state === 'error' ? (
                <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-primary" />
              ) : status.state === 'uploaded' ? (
                <CheckCircle2 aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-success" />
              ) : previewUrl ? (
                <img src={previewUrl} alt="" className="mt-0.5 size-7 shrink-0 rounded object-cover border" />
              ) : (
                <FileImage aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-muted-foreground" />
              )}
              <div className="min-w-0 flex-1">
                <p className="break-all font-semibold">{file.name}</p>
                <p role={status.state === 'error' ? 'alert' : 'status'} className={status.state === 'error' ? 'mt-1 font-medium text-amber-800 dark:text-amber-300' : 'mt-1 text-muted-foreground'}>
                  {status.message ?? (status.state === 'uploaded' ? 'Uploaded' : status.state === 'selected' ? 'Ready to edit' : status.state === 'uploading' ? (status.progress === 100 ? 'Finishing…' : `Uploading · ${status.progress ?? 0}%`) : 'Waiting…')}
                </p>
                {status.state === 'uploading' && <progress aria-label={`Upload progress for ${file.name}`} max={100} value={status.progress ?? 0} className="mt-2 h-1.5 w-full accent-primary" />}
              </div>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
