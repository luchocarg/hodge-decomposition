#!/usr/bin/env python3
"""End-to-end integration tests for the compiled `hodge-cli` binary.

Verifies `--version`, `--help`, JSON/file/stdin modes, `--text`, `--csv`, `--tsv`,
`--tolerance`, `--max-iterations`, JSON output schemas, `"labels"` omission vs.
attachment, and exit codes (0 on success, 1 on parse/validation/CLI flag errors).

Usage:
  python3 scripts/cli-test.py /path/to/hodge-cli
  python3 scripts/cli-test.py docker run --rm -i -v "$PWD:/workspace" -w /workspace hodge-engine:dev cabal run -v0 hodge-cli --
"""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def run_cli(cmd_prefix: list[str], args: list[str], stdin_text: str | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd_prefix + args,
        input=stdin_text,
        text=True,
        capture_output=True,
        cwd=REPO_ROOT,
        check=False,
    )


def assert_close(actual: float, expected: float, tol: float, label: str) -> None:
    if not math.isclose(actual, expected, rel_tol=0.0, abs_tol=tol):
        raise AssertionError(f"{label}: expected {expected}, got {actual} (tol={tol})")


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python3 scripts/cli-test.py <hodge-cli-binary-or-command...>", file=sys.stderr)
        return 2

    cmd_prefix = sys.argv[1:]
    passed = 0

    def ok(label: str) -> None:
        nonlocal passed
        passed += 1
        print(f"  [OK] {label}")

    print("[hodge-cli] Running end-to-end CLI binary tests...")

    # 1. --version
    res = run_cli(cmd_prefix, ["--version"])
    assert res.returncode == 0, f"--version failed: rc={res.returncode}, stderr={res.stderr}"
    assert res.stdout.strip() == "hodge-cli 0.2.2.0", f"unexpected version: {res.stdout!r}"
    ok("--version exits 0 and prints hodge-cli 0.2.2.0")

    # 2. --help / -h / no args
    for help_args in ([], ["-h"], ["--help"], ["decompose", "--help"], ["rank", "-h"]):
        res = run_cli(cmd_prefix, help_args)
        assert res.returncode == 0, f"help {help_args} failed: rc={res.returncode}"
        assert "Usage:" in res.stdout, f"missing Usage in help output for {help_args}"
    ok("--help, -h, no-args, and subcommand --help exit 0 with Usage")

    # 3. decompose JSON from file
    res = run_cli(cmd_prefix, ["decompose", "examples/condorcet_triangle.json"])
    assert res.returncode == 0, f"decompose file failed: rc={res.returncode}, out={res.stdout}, err={res.stderr}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["isConservative"] is False
    assert payload["result"]["diagnostics"]["triangleCount"] == 1
    assert "labels" not in payload["result"], "numeric JSON decompose must omit labels"
    assert_close(payload["result"]["energy"]["curlRatio"], 1.0, 1e-9, "condorcet curlRatio")
    ok("decompose examples/condorcet_triangle.json exits 0 (curlRatio=1.0, no labels)")

    # 4. decompose JSON from stdin
    c4_json = (REPO_ROOT / "examples/harmonic_4cycle.json").read_text(encoding="utf-8")
    res = run_cli(cmd_prefix, ["decompose"], stdin_text=c4_json)
    assert res.returncode == 0, f"decompose stdin failed: rc={res.returncode}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["diagnostics"]["triangleCount"] == 0
    assert_close(payload["result"]["energy"]["harmonicRatio"], 1.0, 1e-9, "harmonic_4cycle harmonicRatio")
    ok("decompose < examples/harmonic_4cycle.json exits 0 (harmonicRatio=1.0)")

    # 5. decompose --text from stdin
    sample_graph = (REPO_ROOT / "examples/sample.graph").read_text(encoding="utf-8")
    res = run_cli(cmd_prefix, ["decompose", "--text"], stdin_text=sample_graph)
    assert res.returncode == 0, f"decompose --text failed: rc={res.returncode}, out={res.stdout}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert len(payload["result"]["edges"]) > 0
    ok("decompose --text < examples/sample.graph exits 0")

    # 6. decompose --csv with --tolerance and --max-iterations
    csv_tri = "from,to,flow,weight\nA,B,4.0,1.0\nB,C,4.0,1.0\nC,A,4.0,1.0\n"
    res = run_cli(cmd_prefix, ["decompose", "--csv", "--tolerance", "1e-12", "--max-iterations", "500"], stdin_text=csv_tri)
    assert res.returncode == 0, f"decompose --csv failed: rc={res.returncode}, out={res.stdout}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["labels"] == {"1": "A", "2": "B", "3": "C"}
    assert_close(payload["result"]["energy"]["curlRatio"], 1.0, 1e-9, "csv 3-cycle curlRatio")
    ok("decompose --csv --tolerance 1e-12 --max-iterations 500 exits 0 with labels")

    # 7. decompose --tsv from stdin
    tsv_tri = "Alpha\tBeta\t4.0\nBeta\tGamma\t4.0\nGamma\tAlpha\t4.0\n"
    res = run_cli(cmd_prefix, ["decompose", "--tsv"], stdin_text=tsv_tri)
    assert res.returncode == 0, f"decompose --tsv failed: rc={res.returncode}, out={res.stdout}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["labels"] == {"1": "Alpha", "2": "Beta", "3": "Gamma"}
    assert_close(payload["result"]["energy"]["curlRatio"], 1.0, 1e-9, "tsv 3-cycle curlRatio")
    ok("decompose --tsv exits 0 with labels")

    # 8. rank JSON from file
    res = run_cli(cmd_prefix, ["rank", "examples/hodgerank_tournament.json"])
    assert res.returncode == 0, f"rank JSON failed: rc={res.returncode}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["ranking"][0]["item"] == 1
    assert "labels" not in payload["result"], "numeric JSON rank must omit labels"
    ok("rank examples/hodgerank_tournament.json exits 0 (item 1 #1, no labels)")

    # 9. rank --csv WC 2022 Group E (Goal Diff)
    res = run_cli(cmd_prefix, ["rank", "--csv", "examples/wc2022_group_e.csv"])
    assert res.returncode == 0, f"rank --csv WC2022 failed: rc={res.returncode}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    labels = payload["result"]["labels"]
    top_item = str(payload["result"]["ranking"][0]["item"])
    assert labels[top_item] == "Spain", f"expected Spain #1, got {labels[top_item]}"
    assert_close(payload["result"]["metrics"]["globalConsistency"], 25.5 / 56.0, 1e-9, "WC2022 R^2")
    ok("rank --csv examples/wc2022_group_e.csv exits 0 (Spain #1, R^2=45.54%)")

    # 10. rank --csv WC 2022 Group E (WDL)
    res = run_cli(cmd_prefix, ["rank", "--csv", "examples/wc2022_group_e_wdl.csv"])
    assert res.returncode == 0, f"rank --csv WC2022 WDL failed: rc={res.returncode}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    labels = payload["result"]["labels"]
    top_item = str(payload["result"]["ranking"][0]["item"])
    assert labels[top_item] == "Japan", f"expected Japan #1, got {labels[top_item]}"
    assert_close(abs(payload["result"]["topInconsistentTriangles"][0]["flowCurl"]), 3.0, 1e-9, "WDL flowCurl")
    ok("rank --csv examples/wc2022_group_e_wdl.csv exits 0 (Japan #1, |flowCurl|=3)")

    # 11. rank --tsv from stdin
    tsv_rank = "from\tto\tscore\nA\tB\t2\nB\tC\t3\nA\tC\t5\n"
    res = run_cli(cmd_prefix, ["rank", "--tsv"], stdin_text=tsv_rank)
    assert res.returncode == 0, f"rank --tsv failed: rc={res.returncode}"
    payload = json.loads(res.stdout)
    assert payload["ok"] is True
    assert payload["result"]["labels"][str(payload["result"]["ranking"][0]["item"])] == "A"
    assert_close(payload["result"]["metrics"]["globalConsistency"], 1.0, 1e-9, "transitive TSV R^2")
    ok("rank --tsv exits 0 (transitive A #1, R^2=1.0)")

    # 12. Error exit code 1 with structured JSON envelopes
    res = run_cli(cmd_prefix, ["rank", "--csv"], stdin_text="Japan,Japan,1.0\n")
    assert res.returncode == 1
    payload = json.loads(res.stdout)
    assert payload["ok"] is False and payload["error"]["code"] == "SELF_COMPARISON"

    res = run_cli(cmd_prefix, ["decompose", "--csv"], stdin_text="A,B,bad\n")
    assert res.returncode == 1
    payload = json.loads(res.stdout)
    assert payload["ok"] is False and payload["error"]["code"] == "JSON_DECODE_ERROR"

    res = run_cli(cmd_prefix, ["decompose"], stdin_text='{"nodes": "bad')
    assert res.returncode == 1
    payload = json.loads(res.stdout)
    assert payload["ok"] is False and payload["error"]["code"] == "JSON_DECODE_ERROR"
    ok("Semantic & decode failures exit 1 with valid JSON error envelopes")

    # 13. Invalid CLI arguments exit 1 with stderr diagnostics
    bad_invocations = [
        ["unknown-cmd"],
        ["rank", "--text"],
        ["decompose", "--bogus"],
        ["decompose", "--tolerance", "notanumber"],
        ["decompose", "--tolerance"],
        ["rank", "--max-iterations", "abc"],
        ["rank", "--max-iterations"],
        ["decompose", "file1.json", "file2.json"],
    ]
    for bad_args in bad_invocations:
        res = run_cli(cmd_prefix, bad_args)
        assert res.returncode == 1, f"expected exit 1 for {bad_args}, got {res.returncode}"
        assert "Error:" in res.stderr, f"expected Error: on stderr for {bad_args}, got {res.stderr!r}"
    ok("Invalid commands, flags, missing values, and extra args exit 1 with stderr Error:")

    print(f"All {passed} hodge-cli end-to-end checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
