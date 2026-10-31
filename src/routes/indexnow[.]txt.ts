import { createFileRoute } from '@tanstack/react-router';
import { getServerIndexNowKey } from '@/lib/indexnow.server';

export const Route = createFileRoute('/indexnow.txt')({
  server: {
    handlers: {
      GET: async () => {
        const key = getServerIndexNowKey();
        if (!key) {
          return new Response('IndexNow key not configured', {
            status: 404,
            headers: {
              'Content-Type': 'text/plain; charset=utf-8',
              'Cache-Control': 'no-store',
            },
          });
        }

        return new Response(key, {
          status: 200,
          headers: {
            'Content-Type': 'text/plain; charset=utf-8',
            'Cache-Control': 'public, max-age=3600',
          },
        });
      },
    },
  },
});
