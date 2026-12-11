#!/usr/bin/env python3
"""Select Build 253 CI job & iOS UI coverage from the exact diff; unknown inputs fail closed to full."""

import argparse
import json
import os
import re
import subprocess
from pathlib import Path

LIVE_PLANNING_UI = "SAVEUITests/LivePlanningReviewUITests"
ONBOARDING_UI = "SAVEUITests/SAVEOnboardingCarouselTests"

# Build 253 shipping UI test suite (replaces retired InkNotebook / Atlas / Coral T3 rails).
FULL = [
    LIVE_PLANNING_UI,
    ONBOARDING_UI,
]

NON_IOS_PREFIXES = (
    "specs/",
    "docs/",
    "design-prompts/",
    "design-assets/",
    "backend/",
    "save-rn/",
    "services/",
    "supabase/",
    "fixtures/",
    "web/",
    ".well-known/",
    "Tests/ci/",
)

BACKEND_SHARED_PATHS = (
    "backend/",
    "supabase/",
    "docs/2026-08-04-backend-rebuild-runbook.md",
)

SAVE_CONTRACT_SHARED_PATHS = (
    "save-rn/",
    "fixtures/",
    "project.yml",
    "vercel.json",
    "web/",
    ".well-known/",
    "SAV-EClip/",
    "SAV-E.xcodeproj/xcshareddata/xcschemes/",
)

UNIT_TEST_PREFIXES = (
    "Tests/SAVETests/",
    "Tests/SocialPlacePipelineTests/",
)


def result(
    profile,
    tests,
    *,
    run=True,
    units=None,
    backend=False,
    save_contracts=False,
    evidence_rubric=False,
):
    if units is None:
        units = run
    return {
        "profile": profile,
        "run": run,
        "ui": bool(tests),
        "units": units,
        "tests": list(tests),
        "backend": backend,
        "save_contracts": save_contracts,
        "evidence_rubric": evidence_rubric,
    }


def select(paths, *, full=False):
    if full or not paths:
        return result(
            "full",
            FULL,
            run=True,
            units=True,
            backend=True,
            save_contracts=True,
            evidence_rubric=True,
        )

    backend = False
    save_contracts = False
    evidence_rubric = False
    ios_unit_only = False
    onboarding_only = False
    live_map_only = False
    needs_full_ios = False

    for path in paths:
        if path == ".github/workflows/ci.yml":
            backend = True
            save_contracts = True
            evidence_rubric = True
            needs_full_ios = True
            continue
        if path.startswith(BACKEND_SHARED_PATHS):
            backend = True
        if path.startswith(SAVE_CONTRACT_SHARED_PATHS):
            save_contracts = True
        if path.startswith("services/evidence-rubric/"):
            evidence_rubric = True
            continue
        if path == "vercel.json" or path.endswith(".md") or path.startswith(NON_IOS_PREFIXES):
            continue
        if path.startswith(UNIT_TEST_PREFIXES) and path.endswith(".swift"):
            ios_unit_only = True
            continue
        if path.startswith("SAV-E/Views/Onboarding/") or path == "Tests/SAVEUITests/SAVEOnboardingCarouselTests.swift":
            onboarding_only = True
            continue
        if path.startswith("Prototypes/DatePlanDemo/Main/") or path == "Tests/SAVEUITests/LivePlanningReviewUITests.swift":
            live_map_only = True
            continue
        needs_full_ios = True

    if needs_full_ios:
        return result(
            "full",
            FULL,
            run=True,
            units=True,
            backend=backend,
            save_contracts=save_contracts,
            evidence_rubric=evidence_rubric,
        )

    selected_ui = []
    profiles = []
    if live_map_only:
        selected_ui.append(LIVE_PLANNING_UI)
        profiles.append("live-map")
    if onboarding_only:
        selected_ui.append(ONBOARDING_UI)
        profiles.append("onboarding")

    if selected_ui:
        return result(
            "+".join(profiles),
            selected_ui,
            run=True,
            units=True,
            backend=backend,
            save_contracts=save_contracts,
            evidence_rubric=evidence_rubric,
        )

    if ios_unit_only:
        return result(
            "unit",
            [],
            run=True,
            units=True,
            backend=backend,
            save_contracts=save_contracts,
            evidence_rubric=evidence_rubric,
        )

    return result(
        "non-ios",
        [],
        run=False,
        units=False,
        backend=backend,
        save_contracts=save_contracts,
        evidence_rubric=evidence_rubric,
    )


def changed_paths(base):
    if not re.fullmatch(r"[0-9a-f]{40}", base):
        raise ValueError("missing or invalid base SHA")
    raw = subprocess.check_output([
        "git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD", "--",
    ])
    return [p.decode("utf-8") for p in raw.split(b"\0") if p]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = parser.parse_args()

    paths = []
    if os.environ.get("GITHUB_EVENT_NAME") == "pull_request":
        try:
            paths = changed_paths(os.environ.get("PR_BASE_SHA", ""))
            plan = select(paths)
            reason = "exact base-to-checkout diff; unknown paths fail closed to full"
        except (ValueError, UnicodeError, subprocess.CalledProcessError) as error:
            plan = select([], full=True)
            reason = f"diff unavailable; full coverage: {type(error).__name__}"
    else:
        plan = select([], full=True)
        reason = "non-PR runs always execute full coverage"

    plan.update(reason=reason, changed_paths=paths)
    args.output_dir.mkdir(parents=True, exist_ok=True)
    (args.output_dir / "ios-test-selection.json").write_text(json.dumps(plan, indent=2) + "\n")
    (args.output_dir / "ios-ui-args.txt").write_text(
        "".join(f"-only-testing:{test}\n" for test in plan["tests"])
    )

    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with open(github_output, "a", encoding="utf-8") as output:
            for key in ("profile", "run", "ui", "units", "backend", "save_contracts", "evidence_rubric"):
                value = str(plan[key]).lower() if isinstance(plan[key], bool) else plan[key]
                output.write(f"{key}={value}\n")

    github_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if github_summary:
        with open(github_summary, "a", encoding="utf-8") as summary:
            summary.write(f"### CI coverage: `{plan['profile']}`\n\n{reason}.\n\n")
            summary.write(
                f"- iOS build: `{plan['run']}` | units: `{plan['units']}` | UI selectors: `{len(plan['tests'])}`\n"
                f"- Backend: `{plan['backend']}` | save-contracts: `{plan['save_contracts']}` | evidence-rubric: `{plan['evidence_rubric']}`\n\n"
            )
            for test in plan["tests"]:
                summary.write(f"- `{test}`\n")

    print(json.dumps(plan, indent=2))


if __name__ == "__main__":
    main()
