# Utils

Small, stateless helpers with no framework dependencies.

| Module | Purpose |
| --- | --- |
| `datetime.py` | `utc_now()` / `to_iso()` — every timestamp in the system is timezone-aware UTC |

## Rules

- **No imports from `app.api`, `app.services` or `app.schemas`.** Utils sit at
  the bottom of the dependency graph; anything that needs those layers is not a
  util.
- **Pure and stateless.** No module-level mutable state, no I/O, no network.
- **Trivially testable.** If a helper needs a fixture to test, it probably
  belongs in `app/services/`.

Candidates for this package as the service grows: text chunking for LLM context
windows, token counting, retry/backoff decorators, file-type sniffing for
document uploads.
