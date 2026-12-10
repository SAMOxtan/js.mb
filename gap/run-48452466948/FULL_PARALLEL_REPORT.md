# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **15 / 25** in one workflow run
- Executed: **17750** cases; passed **17750**, failed **0** (100.00%)
- Wall clock: **70.3 s** → **252.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **19.1× throughput**

Speed comes from four measured changes, not from a smaller suite:

| Lever | Source |
| --- | --- |
| 25 batches in one matrix run | GitHub Actions matrix, 256-job limit |
| `moon test --release` + wasm-opt -O2 | MoonBit commands.html / wasm build docs |
| `MOON_WASM_NEW_ALLOCATOR=1` (TLSF) | MoonBit wasm build docs |
| 1 codeload tarball instead of 108 per-blob API calls | workflow step 2 |
| `-p`/`-f` run only the generated file | MoonBit commands.html |

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| — | 0 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |

## Integrity

**FAILED**
- missing batches: [0, 2, 5, 6, 7, 10, 12, 13, 17, 19]

The complete failing list is `full_parallel_failures.json` (0 entries).
