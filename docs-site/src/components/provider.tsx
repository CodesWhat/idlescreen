"use client";

import { RootProvider } from "fumadocs-ui/provider/next";
import { type ComponentProps, lazy, type ReactNode, Suspense, useEffect, useLayoutEffect, useRef } from "react";
import { SITE_CONFIG } from "@/lib/site-config";

const DefaultSearchDialog = lazy(() => import("fumadocs-ui/components/dialog/search-default"));
const SEARCH_TRIGGERS = "[data-search], [data-search-full]";

// Fumadocs opens its dialog without a Radix trigger, so closing it drops focus to <body>.
// This remembers what had focus when it opened and gives it back.
function SearchDialog(props: ComponentProps<typeof DefaultSearchDialog>) {
  const opener = useRef<Element | null>(null);

  // Safari doesn't focus a button on click, so do it before the dialog opens.
  useEffect(() => {
    const focusTrigger = (event: MouseEvent) => {
      if (event.target instanceof Element) event.target.closest<HTMLElement>(SEARCH_TRIGGERS)?.focus();
    };
    document.addEventListener("click", focusTrigger, true);
    return () => document.removeEventListener("click", focusTrigger, true);
  }, []);

  // A layout effect runs before the dialog moves focus to its input.
  useLayoutEffect(() => {
    if (props.open) opener.current = document.activeElement;
  }, [props.open]);

  useEffect(() => {
    if (props.open) return;
    const target = opener.current;
    opener.current = null;
    if (target instanceof HTMLElement && target.isConnected) target.focus({ preventScroll: true });
  }, [props.open]);

  return (
    <Suspense fallback={null}>
      <DefaultSearchDialog {...props} />
    </Suspense>
  );
}

/*
 * RootProvider carries next-themes (class attribute, follows the system scheme until the
 * visitor picks one) and the search dialog. The index is a static file built by
 * api/search/route.ts, so the client is the static one and needs the basePath.
 */
export function Provider({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <RootProvider
      search={{ SearchDialog, options: { type: "static", api: `${SITE_CONFIG.basePath}/api/search` } }}
    >
      {children}
    </RootProvider>
  );
}
