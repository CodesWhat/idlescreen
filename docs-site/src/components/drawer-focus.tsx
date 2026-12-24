"use client";

import { useSidebar } from "fumadocs-ui/components/sidebar/base";
import { useEffect } from "react";

// Fumadocs' mobile drawer doesn't hold focus. While it's open, everything outside it is inert.
export function DrawerFocus() {
  const { open, mode } = useSidebar();

  useEffect(() => {
    if (!open || mode !== "drawer") return;
    const inerted: Element[] = [];
    let drawer: HTMLElement | null = null;
    // The drawer is still hidden on this frame, and focus() skips hidden elements.
    const frame = requestAnimationFrame(() => {
      drawer = document.getElementById("nd-sidebar-mobile");
      if (!drawer) return;
      drawer.querySelector<HTMLElement>('[aria-controls="nd-sidebar-mobile"]')?.focus();
      // The overlay sits before the drawer and stays live, since clicking it closes the drawer.
      const overlay = drawer.previousElementSibling;
      for (let node: Element = drawer; node !== document.body && node.parentElement; node = node.parentElement) {
        for (const sibling of node.parentElement.children) {
          if (sibling === node || sibling === overlay || sibling.hasAttribute("inert")) continue;
          sibling.setAttribute("inert", "");
          inerted.push(sibling);
        }
      }
    });

    return () => {
      cancelAnimationFrame(frame);
      for (const element of inerted) element.removeAttribute("inert");
      if (document.activeElement === document.body || drawer?.contains(document.activeElement)) {
        document.querySelector<HTMLElement>('#nd-subnav [aria-controls="nd-sidebar-mobile"]')?.focus();
      }
    };
  }, [open, mode]);

  return null;
}
