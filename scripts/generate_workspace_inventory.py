#!/usr/bin/env python3
"""Generate a reproducible source-and-document inventory for this workspace."""

from __future__ import annotations

import os
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "docs" / "inventaire_workspace.md"
EXCLUDED_DIRS = {
    ".git",  # repository internals, not project deliverables
    ".tools",  # locally installed SDK/toolchain
    ".dart_tool",
    ".gradle",
    ".next",
    ".nuxt",
    ".cache",
    ".pytest_cache",
    ".ruff_cache",
    "__pycache__",
    "node_modules",
    "target",
    "build",
    "dist",
    "coverage",
    "DerivedData",
    "Pods",
}
EXCLUDED_FILES = {
    ".env",
    "inventaire_workspace.md",
}


def is_excluded_file(name: str) -> bool:
    if name in EXCLUDED_FILES:
        return True
    if name.startswith(".env.") and name != ".env.example":
        return True
    if name.endswith((".key", ".pem", ".seed", ".pyc", ".pyo", ".pyd")):
        return True
    return name.startswith("wallet") and name.endswith(".json")


def collect() -> tuple[list[str], list[str]]:
    directories: list[str] = []
    files: list[str] = []
    for current, child_dirs, child_files in os.walk(ROOT, followlinks=False):
        child_dirs[:] = sorted(name for name in child_dirs if name not in EXCLUDED_DIRS)
        current_path = Path(current)
        relative = current_path.relative_to(ROOT)
        directories.append("." if not relative.parts else relative.as_posix())
        for name in sorted(child_files):
            if is_excluded_file(name):
                continue
            path = current_path / name
            files.append(path.relative_to(ROOT).as_posix())
    return sorted(directories), sorted(files)


def render() -> str:
    directories, files = collect()
    rows = [
        "# Inventaire des fichiers et dossiers du workspace",
        "",
        "> Généré par `scripts/generate_workspace_inventory.py`. Relancer ce script après l’ajout ou le retrait de fichiers.",
        "> Périmètre : contenu du workspace `workspace/e2ee`, y compris code source, documentation, tests, configurations et fichiers non suivis présents au moment de génération.",
        "> Exclusions : métadonnées internes `.git`, SDK local `.tools` et artefacts/caches régénérables (`node_modules`, `target`, `build`, `dist`, `coverage`, `.dart_tool`, `.gradle`, etc.). Ces répertoires ne constituent pas les sources maintenues du projet.",
        "",
        f"- Dossiers inventoriés : **{len(directories)}**",
        f"- Fichiers inventoriés : **{len(files)}**",
        "",
        "## Dossiers",
        "",
    ]
    rows.extend(f"- `{path}/`" if path != "." else "- `./` (racine)" for path in directories)
    rows.extend(["", "## Fichiers", ""])
    rows.extend(f"- `{path}`" for path in files)
    rows.append("")
    return "\n".join(rows)


if __name__ == "__main__":
    if sys.version_info < (3, 11):
        raise SystemExit("Python 3.11 or newer is required to generate the workspace inventory.")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(render(), encoding="utf-8")
    print(f"Écrit {OUTPUT.relative_to(ROOT)}")
