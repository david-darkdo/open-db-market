/**
 * Combines an optional caller AbortSignal with a bounded timeout AbortSignal
 * so slow upstream or mobile connections fail fast cleanly instead of hanging.
 */
export function combineAbortSignals(
  timeoutMs: number,
  callerSignal?: AbortSignal | null,
): AbortSignal | undefined {
  if (typeof AbortSignal === 'undefined') {
    return callerSignal ?? undefined;
  }

  let timeoutSignal: AbortSignal;
  if (typeof (AbortSignal as unknown as { timeout?: (ms: number) => AbortSignal }).timeout === 'function') {
    timeoutSignal = (AbortSignal as unknown as { timeout: (ms: number) => AbortSignal }).timeout(timeoutMs);
  } else {
    const fallbackController = new AbortController();
    const timer = setTimeout(() => {
      try {
        fallbackController.abort(new DOMException('Request timed out', 'TimeoutError'));
      } catch {
        fallbackController.abort();
      }
    }, timeoutMs);
    if (typeof (timer as unknown as { unref?: () => void }).unref === 'function') {
      (timer as unknown as { unref: () => void }).unref();
    }
    timeoutSignal = fallbackController.signal;
  }

  if (!callerSignal) {
    return timeoutSignal;
  }

  if (typeof (AbortSignal as unknown as { any?: (signals: AbortSignal[]) => AbortSignal }).any === 'function') {
    return (AbortSignal as unknown as { any: (signals: AbortSignal[]) => AbortSignal }).any([
      callerSignal,
      timeoutSignal,
    ]);
  }

  if (callerSignal.aborted) return callerSignal;
  if (timeoutSignal.aborted) return timeoutSignal;

  const combined = new AbortController();
  const onAbort = () => {
    try {
      combined.abort();
    } catch {
      // Ignore already-aborted errors
    }
  };
  callerSignal.addEventListener('abort', onAbort, { once: true });
  timeoutSignal.addEventListener('abort', onAbort, { once: true });
  return combined.signal;
}

export function fetchWithTimeout(
  input: RequestInfo | URL,
  init: RequestInit | undefined,
  headers: Headers,
  timeoutMs = 15_000,
): Promise<Response> {
  const signal = combineAbortSignals(timeoutMs, init?.signal);
  return fetch(input, {
    ...init,
    headers,
    signal,
  });
}
