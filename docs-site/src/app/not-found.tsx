import { FullSearchTrigger } from "fumadocs-ui/layouts/shared/slots/search-trigger";
import type { Metadata } from "next";
import Link from "next/link";

export const metadata: Metadata = { title: "Page not found" };

// Rendered outside the docs layout, so it brings its own main landmark and skip link target.
export default function NotFound() {
  return (
    <main>
      <article
        id="nd-page"
        tabIndex={-1}
        className="mx-auto flex w-full max-w-[900px] flex-col items-start gap-4 px-4 pt-14 md:px-6"
      >
        <h1>Page not found</h1>
        <p className="text-fd-muted-foreground">There's no docs page at this address.</p>
        <FullSearchTrigger className="w-full max-w-xs" />
        <Link href="/" className="text-fd-primary underline underline-offset-3">
          Go to the docs home
        </Link>
      </article>
    </main>
  );
}
