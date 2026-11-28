import { Share2 } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';

type Props = { title: string; path: string; className?: string };

export function ShareListingButton({ title, path, className }: Props) {
  const share = async () => {
    const url = typeof window !== 'undefined' ? new URL(path, window.location.origin).toString() : path;
    try {
      // Share the listing URL only. WhatsApp and other apps then fetch the
      // page's Open Graph title, concise description and wide product image.
      if (typeof navigator !== 'undefined' && typeof navigator.share === 'function') {
        await navigator.share({ title, url });
        return;
      }
      if (typeof navigator !== 'undefined' && navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(url);
        toast.success('Product link copied. You can now share it anywhere.');
        return;
      }
      if (typeof document !== 'undefined') {
        const input = document.createElement('textarea');
        input.value = url; input.setAttribute('readonly', '');
        input.style.position = 'absolute'; input.style.left = '-9999px';
        document.body.appendChild(input); input.select();
        const copied = document.execCommand('copy'); input.remove();
        if (copied) { toast.success('Product link copied.'); return; }
      }
      toast.error('Unable to share automatically. Please copy the page address.');
    } catch (error) {
      if (error instanceof Error && error.name === 'AbortError') return;
      toast.error('Sharing failed. Please try again or copy the page address.');
    }
  };
  return <Button type="button" variant="outline" className={className} onClick={() => void share()} aria-label={'Share ' + title}><Share2 className="size-4" />Share</Button>;
}
