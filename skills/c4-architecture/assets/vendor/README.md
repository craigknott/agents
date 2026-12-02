# Vendored code

## dagre

- Package: [`@dagrejs/dagre`](https://www.npmjs.com/package/@dagrejs/dagre) 3.1.4, the npm `latest` tag on
  2026-12-01 (published 2026-11-24). MIT licence; [LICENSE](LICENSE) is the package's own file.
- File: `dagre.min.js` is `dist/dagre.min.js` from the package, unchanged. It is the browser build: one script that
  defines the global `dagre` and bundles `@dagrejs/graphlib` 4.0.8. Dagre 3 ships no UMD wrapper.
- SHA-256 of `dagre.min.js`: `413e0ebe0fe7bfe47140ad029d7ebf9296f6867d181e1d4a12db87b99feaaf61`. The npm tarball
  matched its registry integrity
  (`sha512-tW3fsvXxSteGpBHgT/hqPxBxTibPw409mH97S6LzXe+ddak2/RtPtYkYPo5gfvzBtnjxrZnoh8ft62zA3LDAZQ==`), and the
  jsDelivr copy of the same path has the same SHA-256.
- `scripts/page.mjs` inlines the file into every generated page. It drops the source-map and licence-pointer comments
  and puts the full licence text before the code, so the page needs no other file.

To update, download the new tarball from the npm registry, check its integrity, copy `package/dist/dagre.min.js` and
`package/LICENSE` here, and update the version and hashes above.

```sh
shasum -a 256 skills/c4-architecture/assets/vendor/dagre.min.js
```
