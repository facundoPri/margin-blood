# The landing page

The twin of [Margin's](https://margin.apps.facundopri.com), with a blood moon over the same valley. A static [Astro](https://astro.build) site, served by Cloudflare as an assets-only Worker. Node 22.23.4 or later.

```sh
npm --prefix site ci
npm --prefix site run dev       # http://localhost:4321
npm --prefix site test          # the answers printed on the page are the engine's
npm --prefix site run build     # site/dist
npm --prefix site run deploy    # builds and uploads; log in once with `npx --prefix site wrangler login`
```

- **The first screen is the app.** `src/margin.wasm` is [`web`](../web/web.blood), the app's markdown, math and blood compiled for the browser, and `src/scripts/gore.ts` runs the app's own [`gore.wgsl`](../gore/native/gore.wgsl) through WebGPU. After changing `calc`, `markdown`, `gore` or `web`, run `scripts/web.sh` and commit the file: deploying needs no Blood.
- Without WebGPU the note still works and its bar says why there is no blood. With reduced motion the blood starts switched off. Without scripts the note is a picture of itself, from `src/note.ts`.
- **Benchmarks** come from [`bench/results.json`](../bench/README.md).
- The tour's pictures are `docs/screenshots/`.
- `src/config.ts` has the addresses. **Download** goes to the latest release of this repository.
- `public/_headers` sets the content security policy: everything comes from this origin.
- The layout, the fonts and the valley are Margin's. `public/fonts/` and `public/assets/` have their licenses.
