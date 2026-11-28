import { Share2 } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';

type Props = { title: string; description?: string | null; path: string; price?: string; ownerName?: string | null; imageUrl?: string | null; className?: string };

export function ShareListingButton({ title, description, path, price, ownerName, imageUrl, className }: Props) {
  const share = async () => {
    const url = typeof window !== 'undefined' ? new URL(path, window.location.origin).toString() : path;
    const summary = (description?.trim() || ('Discover ' + title + ' on Zitro Market.')).replace(/\s+/g, ' ').slice(0, 150);
    const text = [title, price ? ('Price: ' + price) : null, ownerName ? ('Seller: ' + ownerName) : null, summary, url].filter(Boolean).join('\n');
    try {
      if (typeof navigator !== 'undefined' && typeof navigator.share === 'function') {
        if (imageUrl && typeof File !== 'undefined') {
          try {
            const response = await fetch(imageUrl, { mode: 'cors' });
            if (response.ok) {
              const blob = await response.blob();
              if (blob.type.startsWith('image/')) {
                const ext = (blob.type.split('/')[1] || 'jpg').replace('jpeg', 'jpg');
                const file = new File([blob], 'zitro-listing.' + ext, { type: blob.type });
                const files = [file];
                if (navigator.canShare?.({ files })) { await navigator.share({ files, title, text }); return; }
              }
            }
          } catch { /* Fall back to the standard link share when media sharing is unavailable. */ }
        }
        await navigator.share({ title, text, url });
        return;
      }
      if (typeof navigator !== 'undefined' && navigator.clipboard?.writeText) { await navigator.clipboard.writeText(text); toast.success('Product details and link copied.'); return; }
      if (typeof document !== 'undefined') {
        const input = document.createElement('textarea'); input.value = text; input.setAttribute('readonly', '');
        input.style.position = 'absolute'; input.style.left = '-9999px'; document.body.appendChild(input); input.select();
        const copied = document.execCommand('copy'); input.remove();
        if (copied) { toast.success('Product details and link copied.'); return; }
      }
      toast.error('Unable to share automatically. Please copy the page address.');
    } catch (error) { if (error instanceof Error && error.name === 'AbortError') return; toast.error('Sharing failed. Please try again or copy the page address.'); }
  };
  return <Button type="button" variant="outline" className={className} onClick={() => void share()} aria-label={'Share ' + title}><Share2 className="size-4" />Share</Button>;
}
