import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import Cropper, { type Area } from 'react-easy-crop';
import { FlipHorizontal, FlipVertical, RotateCw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Label } from '@/components/ui/label';

/** Renders the cropped/rotated/flipped region to a new image file at the target output size. */
export async function renderEdited(src: string, area: Area, rotation: number, flipH: boolean, flipV: boolean, outWidth: number, type = 'image/jpeg'): Promise<Blob> {
  const img = await new Promise<HTMLImageElement>((res, rej) => {
    const i = new Image();
    i.onload = () => res(i);
    i.onerror = () => rej(new Error('Browser could not render this image for cropping. You can upload the original photo directly.'));
    i.src = src;
  });
  const rad = (rotation * Math.PI) / 180;
  const bw = Math.abs(Math.cos(rad) * img.width) + Math.abs(Math.sin(rad) * img.height);
  const bh = Math.abs(Math.sin(rad) * img.width) + Math.abs(Math.cos(rad) * img.height);
  const stage = document.createElement('canvas'); stage.width = bw; stage.height = bh;
  const s = stage.getContext('2d');
  if (!s) throw new Error('Your browser could not process this photo. Try another browser.');
  s.translate(bw / 2, bh / 2); s.rotate(rad); s.scale(flipH ? -1 : 1, flipV ? -1 : 1); s.drawImage(img, -img.width / 2, -img.height / 2);
  const out = document.createElement('canvas');
  const scale = Math.min(1, outWidth / area.width);
  out.width = Math.round(area.width * scale); out.height = Math.round(area.height * scale);
  const context = out.getContext('2d');
  if (!context) throw new Error('Your browser could not process this photo. Try another browser.');
  context.drawImage(stage, area.x, area.y, area.width, area.height, 0, 0, out.width, out.height);
  return new Promise((res, rej) => out.toBlob(b => (b ? res(b) : rej(new Error('Could not process the image.'))), type, 0.9));
}

export function ImageEditor({ file, aspect, round = false, outWidth, onCancel, onConfirm, busy, feedback, allowTransformControls = true, confirmLabel = 'Save photo' }: {
  file: File; aspect: number; round?: boolean; outWidth: number; busy?: boolean;
  onCancel: () => void; onConfirm: (edited: File) => void | Promise<void>; feedback?: ReactNode;
  allowTransformControls?: boolean; confirmLabel?: string;
}) {
  const processingLock = useRef(false);
  const [processing, setProcessing] = useState(false);
  const [src, setSrc] = useState('');
  const [crop, setCrop] = useState({ x: 0, y: 0 }); const [zoom, setZoom] = useState(1); const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false); const [flipV, setFlipV] = useState(false);
  const [area, setArea] = useState<Area | null>(null); const [preview, setPreview] = useState(''); const [err, setErr] = useState('');
  useEffect(() => { const u = URL.createObjectURL(file); setSrc(u); return () => URL.revokeObjectURL(u); }, [file]);
  const onComplete = useCallback((_: Area, px: Area) => setArea(px), []);
  useEffect(() => {
    if (!src || !area) return;
    let url = ''; const t = setTimeout(async () => { try { const b = await renderEdited(src, area, rotation, flipH, flipV, 480); url = URL.createObjectURL(b); setPreview(url); } catch { /* preview only */ } }, 250);
    return () => { clearTimeout(t); if (url) URL.revokeObjectURL(url); };
  }, [src, area, rotation, flipH, flipV]);
  const confirm = async () => {
    if (!area || busy || processingLock.current) return; setErr('');
    processingLock.current = true; setProcessing(true);
    try { const b = await renderEdited(src, area, rotation, flipH, flipV, outWidth); await onConfirm(new File([b], file.name.replace(/\.\w+$/, '') + '.jpg', { type: 'image/jpeg' })); }
    catch (x) { setErr((x as Error).message); }
    finally { processingLock.current = false; setProcessing(false); }
  };
  return (
    <div role="dialog" aria-modal="true" aria-label="Edit image" className="fixed inset-0 z-[60] flex flex-col overflow-y-auto bg-background p-4">
      <div className="relative mx-auto h-[45vh] w-full max-w-2xl overflow-hidden rounded-lg bg-ink">
        {src && <Cropper image={src} crop={crop} zoom={zoom} rotation={rotation} aspect={aspect} cropShape={round ? 'round' : 'rect'} showGrid={!round}
          transform={`translate(${crop.x}px, ${crop.y}px) rotate(${rotation}deg) scale(${zoom * (flipH ? -1 : 1)}, ${zoom * (flipV ? -1 : 1)})`}
          onCropChange={setCrop} onZoomChange={setZoom} onRotationChange={setRotation} onCropComplete={onComplete} />}
      </div>
      <div className="mx-auto mt-4 w-full max-w-2xl space-y-3">
        <div><Label htmlFor="ie-zoom">Zoom</Label><input id="ie-zoom" type="range" min={1} max={4} step={0.01} value={zoom} onChange={e => setZoom(Number(e.target.value))} className="w-full accent-primary" /></div>
        {allowTransformControls && (
          <>
            <div><Label htmlFor="ie-rot">Rotation · {rotation}°</Label><input id="ie-rot" type="range" min={-180} max={180} step={1} value={rotation} onChange={e => setRotation(Number(e.target.value))} className="w-full accent-primary" /></div>
            <div className="flex flex-wrap gap-2">
              <Button type="button" variant="outline" size="sm" onClick={() => setRotation(r => (r + 90 > 180 ? r - 270 : r + 90))}><RotateCw className="size-4" />Rotate 90°</Button>
              <Button type="button" variant="outline" size="sm" aria-pressed={flipH} onClick={() => setFlipH(v => !v)}><FlipHorizontal className="size-4" />Flip horizontal</Button>
              <Button type="button" variant="outline" size="sm" aria-pressed={flipV} onClick={() => setFlipV(v => !v)}><FlipVertical className="size-4" />Flip vertical</Button>
            </div>
          </>
        )}
        <div className="flex items-center gap-4">
          <span className="text-xs text-muted-foreground">Preview</span>
          {preview && <img src={preview} alt="Edited preview" className={`border ${round ? 'size-20 rounded-full' : 'h-20 w-auto rounded-md'}`} style={round ? undefined : { aspectRatio: String(aspect) }} />}
        </div>
        {err && (
          <div className="space-y-2 rounded-md border border-destructive/30 bg-destructive/10 p-3">
            <p role="alert" className="text-sm text-destructive">{err}</p>
            <Button type="button" variant="secondary" size="sm" disabled={busy || processing} onClick={() => onConfirm(file)}>Upload original directly</Button>
          </div>
        )}
        {feedback}
        <div className="flex gap-2"><Button type="button" disabled={busy || processing || !area} onClick={() => void confirm()}>{busy || processing ? 'Saving…' : confirmLabel}</Button><Button type="button" variant="ghost" disabled={busy || processing} onClick={onCancel}>Cancel</Button></div>
      </div>
    </div>
  );
}
