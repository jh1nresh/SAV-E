#!/usr/bin/env python3
"""Executable contract lints replacing prose rules from AGENTS.md and DESIGN*.md."""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

RETIRED_LEGACY_VIEWS = (
    "SaveDoodleHomeView",
    "SaveDoodleMapView",
    "SaveHomeView",
    "SaveOriginView",
    "SavePlanView",
    "SaveKraftStampFaceView",
    "SaveAtlasProductionBridge",
    "LanguageSettingsView",
)


class AgentContractLintTests(unittest.TestCase):
    def test_no_hardcoded_pro_price_in_production_swift(self):
        scan_roots = [
            ROOT / "SAV-E",
            ROOT / "SAV-EClip",
            ROOT / "SAV-EShared",
            ROOT / "Prototypes/DatePlanDemo/Main",
        ]
        violations = []
        for base in scan_roots:
            if not base.exists():
                continue
            for path in base.rglob("*.swift"):
                if "Legacy" in path.parts:
                    continue
                text = path.read_text(encoding="utf-8", errors="ignore")
                if re.search(r'\$6\.99|\b6\.99\b', text):
                    violations.append(path.relative_to(ROOT).as_posix())
        self.assertEqual(
            violations,
            [],
            f"Hardcoded $6.99 price violates StoreKit localization rule: {violations}",
        )

    def test_no_wrong_app_group_identifier(self):
        scan_roots = [
            ROOT / "SAV-E",
            ROOT / "SAV-EClip",
            ROOT / "SAV-EShareExtension",
            ROOT / "SAV-EShared",
            ROOT / "project.yml",
        ]
        violations = []
        for item in scan_roots:
            files = [item] if item.is_file() else list(item.rglob("*"))
            for path in files:
                if not path.is_file() or path.suffix not in (".swift", ".plist", ".entitlements", ".yml"):
                    continue
                if "group.com.wanderly.app.shared" in path.read_text(encoding="utf-8", errors="ignore"):
                    violations.append(path.relative_to(ROOT).as_posix())
        self.assertEqual(
            violations,
            [],
            f"Forbidden App Group group.com.wanderly.app.shared found in: {violations}",
        )

    def test_app_clip_has_no_mapkit_imports(self):
        clip_dir = ROOT / "SAV-EClip"
        violations = []
        for path in clip_dir.rglob("*.swift"):
            text = path.read_text(encoding="utf-8", errors="ignore")
            if re.search(r"^\s*import\s+MapKit\b", text, re.MULTILINE):
                violations.append(path.relative_to(ROOT).as_posix())
        self.assertEqual(
            violations,
            [],
            f"SAV-EClip must not import MapKit: {violations}",
        )

    def test_app_clip_does_not_bundle_full_iansui_subset(self):
        project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
        clip_idx = project_yml.find("  SAVEClip:")
        self.assertGreater(clip_idx, -1, "SAVEClip target not found in project.yml")
        next_target = re.search(r"\n  [A-Za-z0-9_-]+:\n", project_yml[clip_idx + 12 :])
        clip_section = (
            project_yml[clip_idx : clip_idx + 12 + next_target.start()]
            if next_target
            else project_yml[clip_idx:]
        )
        self.assertNotIn(
            "Iansui-SavvySubset.ttf",
            clip_section,
            "SAVEClip must ship Iansui-ClipTitles.ttf only, never Iansui-SavvySubset.ttf",
        )
        self.assertIn("Iansui-ClipTitles.ttf", clip_section)

    def test_ink_notebook_does_not_instantiate_retired_legacy_views(self):
        ink_dir = ROOT / "SAV-E/Views/InkNotebook"
        violations = []
        pattern = re.compile(r"\b(" + "|".join(RETIRED_LEGACY_VIEWS) + r")\b")
        for path in ink_dir.rglob("*.swift"):
            text = path.read_text(encoding="utf-8", errors="ignore")
            hits = sorted(set(pattern.findall(text)))
            if hits:
                violations.append(f"{path.relative_to(ROOT).as_posix()}: {hits}")
        self.assertEqual(
            violations,
            [],
            f"InkNotebook references retired legacy views: {violations}",
        )

    def test_no_wrong_stack_react_native_skills(self):
        forbidden_tokens = ("react-native-reanimated", "@shopify/flash-list", "expo-router")
        violations = []
        for skill_root in (ROOT / ".agents/skills", ROOT / ".cursor/skills"):
            if not skill_root.exists():
                continue
            for path in skill_root.rglob("*.md"):
                text = path.read_text(encoding="utf-8", errors="ignore")
                hits = [tok for tok in forbidden_tokens if tok in text]
                if hits:
                    violations.append(f"{path.relative_to(ROOT).as_posix()}: {hits}")
        self.assertEqual(
            violations,
            [],
            f"Wrong-stack React Native/Expo skill found in native iOS repo: {violations}",
        )

    def test_agents_docs_have_no_personal_paths_or_broken_file_links(self):
        personal_path_re = re.compile(r"(?:~/|/Users/)")
        file_ref_re = re.compile(r"`((?:SAV-E|backend|scripts|Tests|DESIGN|src)/[A-Za-z0-9_./-]+\.[A-Za-z0-9]+)`")
        violations = []
        for path in sorted(ROOT.rglob("AGENTS.md")):
            if any(x in path.parts for x in (".git", "node_modules", ".build")):
                continue
            rel = path.relative_to(ROOT).as_posix()
            text = path.read_text(encoding="utf-8")
            if personal_path_re.search(text):
                violations.append(f"{rel}: contains personal machine path (~/ or /Users/)")
            base_dir = path.parent
            for match in file_ref_re.finditer(text):
                target = match.group(1)
                if not (base_dir / target).exists() and not (ROOT / target).exists():
                    violations.append(f"{rel}: broken path reference `{target}`")
        self.assertEqual(violations, [], f"AGENTS.md hygiene violations: {violations}")

    def test_readme_matches_non_trip_planning_product_boundary(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertNotRegex(
            readme,
            re.compile(r"trip planning|→\s*Plan\b", re.IGNORECASE),
            "README.md contradicts non-trip-planning product boundary",
        )

    def test_backend_agents_has_no_stale_node18_workaround(self):
        backend_agents = ROOT / "backend/AGENTS.md"
        if backend_agents.exists():
            text = backend_agents.read_text(encoding="utf-8")
            self.assertNotIn(
                "Node 18",
                text,
                "backend/AGENTS.md contains stale Node 18 note conflicting with package.json engines >= 20",
            )


if __name__ == "__main__":
    unittest.main()
