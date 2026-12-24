import { defineConfig } from "fumadocs-mdx/config";

export default defineConfig({
  mdxOptions: {
    // Code blocks take the dark code surface in both modes (see globals.css).
    rehypeCodeOptions: { themes: { light: "github-dark-default", dark: "github-dark-default" } },
  },
});
