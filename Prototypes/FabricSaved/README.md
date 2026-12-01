# Saved Fabric exploration

A standalone, dependency-free browser prototype for opening a city collection as a folding fabric list. Start with **v2**; v1 is retained only as the earlier flat accordion comparison.

```bash
python3 -m http.server 8876 --bind 127.0.0.1 --directory Prototypes/FabricSaved
```

Open http://127.0.0.1:8876/v2/ . Use the button, drag the fabric downward, or adjust the fold slider. Once open, select a place to view its sample detail. Reduced motion uses the same actions without travelling folds.

```bash
node --check Prototypes/FabricSaved/v2/fabric.mjs
node Prototypes/FabricSaved/v2/model.test.mjs
```

Design reference: [Fabric map component by AdityaSur11](https://x.com/AdityaSur11/status/2127319220728074315). This explores that interaction with Savvy's pink/purple palette; it is not a claim of exact recreation or a physical cloth solver.

All records are static samples, not user collections. `shop.jpg` is the existing local HuTao City Hall branch preview image, reused as a fixture; it is not a new photo integration. No credentials, account data, external API requests, paid services, or production changes are included. No Xcode project or App entry point references this directory. App integration and photo publication clearance remain separate work.

See [v2/README.md](v2/README.md) for the behavioral contract, observed browser checks, independent review and limitations. This PR has no predecessor dependency on the currently open App PRs; it can be reviewed independently. GitHub Actions remain disabled, so required remote CI is pending rather than waived.
