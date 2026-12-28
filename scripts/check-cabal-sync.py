#!/usr/bin/env python3
"""Verify synchronization between package.yaml (hpack) and Engine.cabal.

Zero-dependency Python 3 checker suitable for local hooks, Docker builds, and CI.
Checks:
  1. Package metadata (name, version, license, license-file, synopsis, description)
  2. Flag declarations (description, manual, default)
  3. Exact component set (library, executables, test-suites, benchmarks)
  4. Per-component main-is, hs-source-dirs, normalized build-depends,
     unconditional ghc-options, and conditional `if flag(...)` blocks
  5. Module discovery parity against `.hs` files on disk under each source-dir
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PACKAGE_YAML = REPO_ROOT / "package.yaml"
ENGINE_CABAL = REPO_ROOT / "Engine.cabal"


def normalize_dep(dep: str) -> str:
    """Normalize whitespace around Cabal version constraint operators."""
    s = " ".join(dep.strip().split())
    s = re.sub(r"\s*(>=|<=|==|!=|&&|\|\||>|<)\s*", r" \1 ", s)
    return " ".join(s.split())


def unquote_yaml(val: str) -> str:
    val = val.strip()
    if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
        return val[1:-1]
    return val


def parse_yaml_lines(text: str) -> dict:
    """Minimal indentation-based YAML parser covering hpack package.yaml constructs."""
    raw_lines: list[tuple[int, str]] = []
    for line in text.splitlines():
        stripped = line.lstrip(" ")
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(line) - len(stripped)
        raw_lines.append((indent, stripped.rstrip()))

    def parse_block(idx: int, min_indent: int):
        if idx >= len(raw_lines):
            return {}, idx
        indent0, content0 = raw_lines[idx]
        if content0.startswith("- "):
            return parse_list(idx, indent0)
        return parse_map(idx, indent0)

    def parse_list(idx: int, list_indent: int):
        items = []
        while idx < len(raw_lines):
            indent, content = raw_lines[idx]
            if indent < list_indent or (indent == list_indent and not content.startswith("- ")):
                break
            if indent != list_indent:
                raise ValueError(f"Unexpected indentation in YAML list: {content!r}")
            item_rest = content[2:].strip()
            idx += 1
            if ":" in item_rest and not item_rest.startswith("-"):
                k, _, v = item_rest.partition(":")
                k = k.strip()
                v = v.strip()
                obj: dict = {}
                if v:
                    obj[k] = unquote_yaml(v)
                else:
                    if idx < len(raw_lines) and raw_lines[idx][0] > list_indent:
                        obj[k], idx = parse_block(idx, raw_lines[idx][0])
                    else:
                        obj[k] = None
                # Continue reading sibling keys inside this list-item mapping
                if idx < len(raw_lines) and raw_lines[idx][0] > list_indent:
                    nested_indent = raw_lines[idx][0]
                    extra, idx = parse_map(idx, nested_indent)
                    obj.update(extra)
                items.append(obj)
            else:
                items.append(unquote_yaml(item_rest))
        return items, idx

    def parse_map(idx: int, map_indent: int):
        mapping: dict = {}
        while idx < len(raw_lines):
            indent, content = raw_lines[idx]
            if indent < map_indent:
                break
            if indent > map_indent:
                raise ValueError(f"Unexpected indentation in YAML map: {content!r}")
            if content.startswith("- "):
                break
            key, sep, val = content.partition(":")
            if not sep:
                raise ValueError(f"Expected key: value in package.yaml, got {content!r}")
            key = key.strip()
            val = val.strip()
            idx += 1
            if val:
                mapping[key] = unquote_yaml(val)
            else:
                if idx < len(raw_lines) and raw_lines[idx][0] > map_indent:
                    mapping[key], idx = parse_block(idx, raw_lines[idx][0])
                else:
                    mapping[key] = {}
        return mapping, idx

    parsed, _ = parse_block(0, 0)
    return parsed


def parse_cabal(text: str) -> dict:
    """Parse top-level metadata, flags, and component stanzas from a .cabal file."""
    result: dict = {
        "meta": {},
        "flags": {},
        "components": {},
    }
    lines = text.splitlines()
    i = 0
    n = len(lines)

    def strip_comment(line: str) -> str:
        if line.lstrip().startswith("--"):
            return ""
        return line.rstrip()

    def collect_indented(start_idx: int, parent_indent: int) -> tuple[list[tuple[int, str]], int]:
        block: list[tuple[int, str]] = []
        j = start_idx
        while j < n:
            cleaned = strip_comment(lines[j])
            if not cleaned.strip():
                j += 1
                continue
            indent = len(cleaned) - len(cleaned.lstrip(" "))
            if indent <= parent_indent:
                break
            block.append((indent, cleaned.strip()))
            j += 1
        return block, j

    def parse_fields(block: list[tuple[int, str]]) -> dict:
        fields: dict = {"conditionals": {}}
        k = 0
        m = len(block)
        while k < m:
            indent, content = block[k]
            if content.startswith("if "):
                cond = content[3:].strip()
                k += 1
                sub: list[tuple[int, str]] = []
                while k < m and block[k][0] > indent:
                    sub.append(block[k])
                    k += 1
                fields["conditionals"][cond] = parse_fields(sub)
                continue

            key, sep, val = content.partition(":")
            if not sep:
                raise ValueError(f"Unexpected line in .cabal stanza: {content!r}")
            key = key.strip().lower()
            val = val.strip()
            k += 1
            cont: list[str] = []
            if val:
                cont.append(val)
            while k < m and block[k][0] > indent:
                cont.append(block[k][1])
                k += 1
            fields[key] = cont
        return fields

    while i < n:
        cleaned = strip_comment(lines[i])
        if not cleaned.strip():
            i += 1
            continue
        indent = len(cleaned) - len(cleaned.lstrip(" "))
        content = cleaned.strip()
        if indent == 0:
            if content.startswith("flag "):
                flag_name = content.split(None, 1)[1].strip()
                block, i = collect_indented(i + 1, 0)
                parsed_flag = parse_fields(block)
                result["flags"][flag_name] = {
                    k: " ".join(v) for k, v in parsed_flag.items() if k != "conditionals"
                }
                continue
            if content == "library":
                block, i = collect_indented(i + 1, 0)
                result["components"]["library"] = parse_fields(block)
                continue
            matched_stanza = False
            for prefix in ("executable ", "test-suite ", "benchmark "):
                if content.startswith(prefix):
                    stanza_name = content.strip()
                    block, i = collect_indented(i + 1, 0)
                    result["components"][stanza_name] = parse_fields(block)
                    matched_stanza = True
                    break
            if matched_stanza:
                continue
            key, sep, val = content.partition(":")
            if sep:
                result["meta"][key.strip().lower()] = val.strip()
        i += 1

    return result


def parse_comma_list(values: list[str]) -> list[str]:
    joined = " ".join(values)
    return [part.strip() for part in joined.split(",") if part.strip()]


def parse_ws_list(values: list[str]) -> list[str]:
    return " ".join(values).split()


def discover_modules(source_dir: Path, main_file: str | None) -> list[str]:
    modules: list[str] = []
    for hs_file in sorted(source_dir.rglob("*.hs")):
        rel = hs_file.relative_to(source_dir)
        if main_file and str(rel) == main_file:
            continue
        mod_name = ".".join(rel.with_suffix("").parts)
        modules.append(mod_name)
    return sorted(modules)


def check_sync() -> list[str]:
    errors: list[str] = []
    pkg = parse_yaml_lines(PACKAGE_YAML.read_text(encoding="utf-8"))
    cabal = parse_cabal(ENGINE_CABAL.read_text(encoding="utf-8"))

    # 1. Top-level package metadata
    for field in ("name", "version", "license", "license-file", "synopsis", "description"):
        y_val = str(pkg.get(field, "")).strip()
        c_val = str(cabal["meta"].get(field, "")).strip()
        if y_val != c_val:
            errors.append(
                f"Metadata mismatch for '{field}': package.yaml={y_val!r} vs Engine.cabal={c_val!r}"
            )

    # 2. Flags
    y_flags = pkg.get("flags", {}) or {}
    c_flags = cabal["flags"]
    if set(y_flags.keys()) != set(c_flags.keys()):
        errors.append(
            f"Flags mismatch: package.yaml={sorted(y_flags)} vs Engine.cabal={sorted(c_flags)}"
        )
    for flag_name, y_flag in y_flags.items():
        c_flag = c_flags.get(flag_name, {})
        for attr in ("description", "manual", "default"):
            yv = str(y_flag.get(attr, "")).strip().lower()
            cv = str(c_flag.get(attr, "")).strip().lower()
            if yv != cv:
                errors.append(
                    f"Flag '{flag_name}.{attr}' mismatch: package.yaml={yv!r} vs Engine.cabal={cv!r}"
                )

    # 3. Build expected component map from package.yaml
    global_deps = [normalize_dep(d) for d in (pkg.get("dependencies") or [])]
    global_ghc_opts = list(pkg.get("ghc-options") or [])
    expected_components: dict[str, dict] = {}

    if "library" in pkg:
        expected_components["library"] = pkg["library"]
    for name, cfg in (pkg.get("executables") or {}).items():
        expected_components[f"executable {name}"] = cfg
    for name, cfg in (pkg.get("tests") or {}).items():
        expected_components[f"test-suite {name}"] = cfg
    for name, cfg in (pkg.get("benchmarks") or {}).items():
        expected_components[f"benchmark {name}"] = cfg

    actual_components = cabal["components"]
    if set(expected_components.keys()) != set(actual_components.keys()):
        errors.append(
            f"Component set mismatch: package.yaml={sorted(expected_components)} "
            f"vs Engine.cabal={sorted(actual_components)}"
        )

    # 4. Per-component checks
    for comp_name, y_cfg in expected_components.items():
        c_cfg = actual_components.get(comp_name)
        if c_cfg is None:
            continue

        # source-dirs
        y_src = y_cfg.get("source-dirs")
        y_srcs = [y_src] if isinstance(y_src, str) else list(y_src or [])
        c_srcs = parse_ws_list(c_cfg.get("hs-source-dirs", []))
        if y_srcs != c_srcs:
            errors.append(
                f"[{comp_name}] source-dirs mismatch: package.yaml={y_srcs} vs Engine.cabal={c_srcs}"
            )

        # main-is
        y_main = y_cfg.get("main")
        c_main = " ".join(c_cfg.get("main-is", [])) or None
        if y_main != c_main:
            errors.append(
                f"[{comp_name}] main-is mismatch: package.yaml={y_main!r} vs Engine.cabal={c_main!r}"
            )

        # build-depends (global + component-specific)
        y_deps = sorted(set(global_deps + [normalize_dep(d) for d in (y_cfg.get("dependencies") or [])]))
        c_deps = sorted(set(normalize_dep(d) for d in parse_comma_list(c_cfg.get("build-depends", []))))
        if y_deps != c_deps:
            missing_in_cabal = sorted(set(y_deps) - set(c_deps))
            extra_in_cabal = sorted(set(c_deps) - set(y_deps))
            errors.append(
                f"[{comp_name}] build-depends mismatch: "
                f"missing in Engine.cabal={missing_in_cabal}, extra in Engine.cabal={extra_in_cabal}"
            )

        # Unconditional ghc-options (global + component-specific)
        y_opts = global_ghc_opts + list(y_cfg.get("ghc-options") or [])
        c_opts = parse_ws_list(c_cfg.get("ghc-options", []))
        if y_opts != c_opts:
            errors.append(
                f"[{comp_name}] ghc-options mismatch: package.yaml={y_opts} vs Engine.cabal={c_opts}"
            )

        # Conditional `when:` blocks vs `if <cond>` blocks
        y_whens = {}
        for clause in (y_cfg.get("when") or []):
            cond = str(clause["condition"]).strip()
            y_whens[cond] = clause
        c_conds = c_cfg.get("conditionals", {})

        if set(y_whens.keys()) != set(c_conds.keys()):
            errors.append(
                f"[{comp_name}] conditional blocks mismatch: "
                f"package.yaml={sorted(y_whens)} vs Engine.cabal={sorted(c_conds)}"
            )
        for cond, clause in y_whens.items():
            c_sub = c_conds.get(cond)
            if c_sub is None:
                continue
            y_c_opts = list(clause.get("ghc-options") or [])
            c_c_opts = parse_ws_list(c_sub.get("ghc-options", []))
            if y_c_opts != c_c_opts:
                errors.append(
                    f"[{comp_name} | if {cond}] ghc-options mismatch: "
                    f"package.yaml={y_c_opts} vs Engine.cabal={c_c_opts}"
                )
            y_buildable = clause.get("buildable")
            c_buildable = " ".join(c_sub.get("buildable", [])) or None
            if (y_buildable is not None) != (c_buildable is not None) or (
                y_buildable is not None and str(y_buildable).lower() != str(c_buildable).lower()
            ):
                errors.append(
                    f"[{comp_name} | if {cond}] buildable mismatch: "
                    f"package.yaml={y_buildable!r} vs Engine.cabal={c_buildable!r}"
                )

        # 5. Discovered modules on disk vs Engine.cabal
        discovered: list[str] = []
        for sdir in y_srcs:
            discovered.extend(discover_modules(REPO_ROOT / sdir, y_main))
        discovered = sorted(discovered)

        if comp_name == "library":
            c_exposed = sorted(parse_ws_list(c_cfg.get("exposed-modules", [])))
            if discovered != c_exposed:
                errors.append(
                    f"[library] exposed-modules out of sync with disk: "
                    f"missing={sorted(set(discovered) - set(c_exposed))}, "
                    f"stale={sorted(set(c_exposed) - set(discovered))}"
                )
        else:
            c_other = sorted(
                m for m in parse_ws_list(c_cfg.get("other-modules", []))
                if not m.startswith("Paths_")
            )
            if discovered != c_other:
                errors.append(
                    f"[{comp_name}] other-modules out of sync with disk: "
                    f"missing={sorted(set(discovered) - set(c_other))}, "
                    f"stale={sorted(set(c_other) - set(discovered))}"
                )

    return errors


def main() -> int:
    errors = check_sync()
    if errors:
        print("FAILED: package.yaml and Engine.cabal are out of sync:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    print("[OK] package.yaml and Engine.cabal are synchronized (metadata, flags, components, deps, and modules).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
