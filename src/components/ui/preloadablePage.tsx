import React, { lazy, useState } from "react";

/**
 * Like React.lazy, plus preload(). React keeps a Suspense fallback on screen for about 0.3 s even when
 * the code is already downloaded, so a preloaded page is rendered directly instead of through lazy.
 */
export function preloadablePage<P extends object>(load: () => Promise<React.ComponentType<P>>) {
  let ready: React.ComponentType<P> | null = null;
  const fetchPage = () => load().then((page) => (ready = page));
  const LazyPage = lazy(() => fetchPage().then((page) => ({ default: page })));
  const Page = (props: P) => {
    // Chosen once per visit: switching while the page is open would reset it.
    const [Current] = useState<React.ElementType>(() => ready ?? LazyPage);
    return <Current {...props} />;
  };
  return Object.assign(Page, { preload: () => { void fetchPage().catch(() => {}); } });
}
