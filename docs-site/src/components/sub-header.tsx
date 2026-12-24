"use client";

import { buttonVariants } from "fumadocs-ui/components/ui/button";
import { useDocsLayout } from "fumadocs-ui/layouts/docs";
import { PanelLeft } from "lucide-react";
import type { ComponentProps } from "react";

const BUTTON = buttonVariants({ variant: "ghost", size: "icon-sm", className: "p-2" });

/*
 * Fumadocs' phone sub-header, as a <nav>. Its own is a <header>, which outside <main> counts as
 * a second banner next to the site header. It has to stay a direct child of the layout, where
 * the max-md:layout: class sets the header height, so it can't just be wrapped.
 */
export function SubHeader(props: ComponentProps<"header">) {
  const { slots } = useDocsLayout();
  const Title = slots.navTitle;
  const Search = slots.searchTrigger ? slots.searchTrigger.sm : null;
  const SidebarTrigger = slots.sidebar.trigger;

  return (
    <nav
      {...props}
      id="nd-subnav"
      aria-label="Docs menu"
      className="[grid-area:header] sticky top-(--fd-docs-row-1) z-30 flex items-center ps-4 pe-2.5 border-b backdrop-blur-sm h-(--fd-header-height) md:hidden max-md:layout:[--fd-header-height:--spacing(14)] bg-fd-background/80"
    >
      {Title && <Title className="inline-flex items-center gap-2.5 font-semibold" />}
      <div className="flex-1" />
      {Search && <Search hideIfDisabled className="p-2" />}
      <SidebarTrigger className={BUTTON}>
        <PanelLeft />
      </SidebarTrigger>
    </nav>
  );
}
