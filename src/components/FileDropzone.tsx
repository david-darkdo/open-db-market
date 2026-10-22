import { useId, useRef, useState, type DragEvent } from 'react';
import { AlertCircle, CheckCircle2, FileImage, Loader2, UploadCloud } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';
import { createSafePreview, selectionKey, type FileUploadStatus, type UploadReporter } from '@/lib/upload-batch';

type Entry = { file: File; status: FileUploadStatus; previewUrl?: string | null };
type Props = {
  title: string;
  guidance: string;
  accept: string;
  multiple?: boolean;
  disabled?: boolean;
  validate: (file: File) => string | null;
  onFiles: (files: File[], report: UploadReporter) => Promise<void> | void;
};

export function FileDropzone({ title, guidance, accept, multiple = false, disabled = false, validate, onFiles }: Props) {
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  const locked = useRef(false);
  const depth = useRef(0);
  const [active, setActive] = useState(false);
  const [working, setWorking] = useState(false);
  const [entries, setEntries] = useState<Entry[]>([]);
  const [error, setError] = useState('');
  const unavailable = disabled || working;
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

  return (
    <div className="space-y-3" aria-busy={working}>
      <div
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
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {entries.length > 0 && (
        <ul aria-label="Selected files" className="divide-y rounded-lg border text-xs">
          {entries.map(({ file, status, previewUrl }, index) => (
            <li key={index} className="flex min-w-0 items-start gap-2.5 px-3 py-3">
              {status.state === 'error' ? (
                <AlertCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-destructive" />
              ) : status.state === 'uploaded' ? (
                <CheckCircle2 aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-success" />
              ) : previewUrl ? (
                <img src={previewUrl} alt="" className="mt-0.5 size-7 shrink-0 rounded object-cover border" />
              ) : (
                <FileImage aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-muted-foreground" />
              )}
              <div className="min-w-0 flex-1">
                <p className="break-all font-semibold">{file.name}</p>
                <p role={status.state === 'error' ? 'alert' : 'status'} className={status.state === 'error' ? 'mt-1 text-destructive' : 'mt-1 text-muted-foreground'}>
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
