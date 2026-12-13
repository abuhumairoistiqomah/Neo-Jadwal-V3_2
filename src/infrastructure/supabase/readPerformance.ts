/** HF11.1: in-flight sharing only. No completed response or error is cached. */
export function createReadFlight<T>() {
  const pending = new Map<string, Promise<T>>();
  return (key: string, read: () => Promise<T>, force = false): Promise<T> => {
    const existing = pending.get(key);
    if (!force && existing) return existing;
    const request = Promise.resolve().then(read);
    pending.set(key, request);
    const cleanup = () => { if (pending.get(key) === request) pending.delete(key); };
    void request.then(cleanup, cleanup);
    return request;
  };
}

// Browser-local diagnostic marks, no payload, names, IDs or telemetry sent.
export async function measureRead<T>(label: string, read: () => Promise<T>): Promise<T> {
  const clock = globalThis.performance;
  const start = clock?.now();
  try { return await read(); }
  finally {
    if (clock && start !== undefined) {
      try {
        const name = `ejadwal:${label}`;
        // Retain the latest sample per operation, keeping memory bounded.
        clock.clearMeasures(name);
        clock.measure(name, { start, end: clock.now() });
      } catch { /* Diagnostics cannot affect a schedule read. */ }
    }
  }
}
