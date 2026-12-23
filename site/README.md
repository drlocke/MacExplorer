# MacExplorer website

The static landing page published with GitHub Pages at <https://drlocke.github.io/MacExplorer/>.

Plain HTML and CSS: no build step, no JavaScript, no trackers, no cookies, no external fonts or CDNs.

| Path | Content |
|---|---|
| `index.html` | English page |
| `de/index.html` | German page |
| `404.html` | Not-found page (uses absolute `/MacExplorer/…` paths, because GitHub Pages serves it for any missing path) |
| `assets/style.css` | The stylesheet (light and dark mode via `prefers-color-scheme`) |
| `assets/*.png` | App icon and screenshots, downscaled copies of `docs/images/` |
| `favicon.png` | 32 px favicon derived from the app icon |

## Deployment

`.github/workflows/pages.yml` deploys this folder as it is on every push to `main` that changes
`site/**` (or the workflow itself), and on demand through **Actions ▸ Pages ▸ Run workflow**. It uses
`actions/configure-pages`, `actions/upload-pages-artifact` and `actions/deploy-pages`.

One-time setup in the repository: **Settings ▸ Pages ▸ Build and deployment ▸ Source: GitHub Actions**.

## Editing

- Preview locally with any static file server, for example `python3 -m http.server -d site 8000`, then
  open <http://localhost:8000/>. (The 404 page's absolute paths only resolve on the published site.)
- Keep the English and German pages in step. Keep links relative (except in `404.html`) so the site
  works under the `/MacExplorer/` path.
- The strongest features have a row with a picture in `#features` (`.showcase`: text and picture side
  by side, every other row mirrored); everything else is a card in `#all-features`. The grid fills
  itself, so a new feature is one more `<li class="card">` in both languages.
- To refresh a screenshot, downscale it from `docs/images/` to 1400 px wide, for example
  `sips -Z 1400 docs/images/home-light.png --out site/assets/home-light.png`, and keep the page small.
- Every image needs a meaningful `alt` text (an empty one only for decorative images).
