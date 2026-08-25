import { ComponentType, lazy, LazyExoticComponent } from "react";

/**
 * Wraps dynamic `import()` with automatic retries for resilient chunk loading.
 * When Vite re-bundles or dev server updates, browser may hold stale chunk paths.
 */
export function lazyWithRetry<T extends ComponentType<any>>(
  componentImport: () => Promise<{ default: T }>
): LazyExoticComponent<T> {
  return lazy(async () => {
    const pageHasBeenForceRefreshed = window.sessionStorage.getItem("retry-lazy-refreshed");

    try {
      return await componentImport();
    } catch (error) {
      console.warn("Dynamic import failed, retrying once...", error);
      try {
        // Wait a brief moment and retry import
        await new Promise((resolve) => setTimeout(resolve, 300));
        return await componentImport();
      } catch (retryError) {
        if (!pageHasBeenForceRefreshed) {
          window.sessionStorage.setItem("retry-lazy-refreshed", "true");
          window.location.reload();
          return new Promise(() => {}); // Never resolves as page is reloading
        }
        throw retryError;
      }
    }
  });
}
