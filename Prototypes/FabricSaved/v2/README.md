# Savvy Fabric v2 — local material study

Goal: replace the v1 height-only accordion with one connected deforming cloth surface. Standalone visual prototype only; no Savvy app, account, collection, source ingestion or deployment changes.

## Contract
- Pink/purple SaveBrandUI palette: FDEBF2 / FCDDEA / 4F43B9 / 231835.
- One continuous UV mesh; folded panels share vertices. Artwork, typography, stitching and cloth texture all deform on that surface.
- Two rounded folds unfold with delayed spring motion; dragging the closed cloth opens it, dragging the open cover lifts the surface locally. Slider can hold an intermediate pose.
- Settled open cloth exposes three semantic HTML place buttons, aligned with the mesh. Closing hides these controls. Keyboard and reduced motion use the same meaningful actions.
- Native HTML dialog with Escape and focus return. WebGL failure/context loss falls back to a usable DOM list.
- One task-scoped WebGL surface with DPR capped at 2; requestAnimationFrame stops when settled or hidden; resources released on pagehide.
- Preserve v1 at ../. No dependencies, paid queries, scraping or source/secret access.

## Scope and limitations
This is procedural bending with springs and local lift, not cloth collision/material physics or a 1:1 reproduction of the reference. Cover linework is schematic, not a geographical map. Three real store names are sample groups, not the user's saved records. Only Hutao has a previously obtained branch-specific storefront photo; the other two use category marks and never borrow unrelated photos.

## Run
From the repository root:

```bash
python3 -m http.server 8876 --bind 127.0.0.1 --directory Prototypes/FabricSaved
```

Open http://127.0.0.1:8876/v2/ . The root URL contains v1 for comparison. No package installation is needed.

## Verification
- `node --check fabric.mjs`
- `node model.test.mjs`
- CUA app-managed browser: initial folded render, slider at 45%, unfolded render, drag down to unfold; first-place photo/detail and third-place no-photo/detail; Escape focus return.
- CUA separate background QA tab: reduced-motion open and close; rapid double toggle and reopen; 390×844 viewport no horizontal overflow, settled data-state=open. Console warnings/errors empty. QA tab closed, viewport reset. User-facing preview remains available.
- Context loss is not injected in the browser; native iPhone performance and full material fidelity have not been verified. Standard WebGL+HTML fallback used; experimental canvas-html not enabled.
- Independent review: PASS, reviewer gallery_tap_cover_review (reuse explicitly approved by user). Reviewed runtime SHA256: aa4fd5d1a845cf841ba6b673935722e612c21af587a9fcdf3fc7b64111f6632a. Independent mock DOM/rAF checks cover 10%/45% partial-drag open, cancel restore, idle settlement and width-only ResizeObserver redraw.
- After the fix, CUA confirmed 10% pose → 230px downward drag → 100% open, updated larger row typography, and no console warnings/errors. Temporary QA tab closed.
