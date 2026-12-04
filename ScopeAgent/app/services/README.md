# Services layer

Business logic lives here. Routers validate input and delegate; they contain no
AI logic, no provider SDK calls and no prompt text.

## Layout

| Module | Responsibility | State |
| --- | --- | --- |
| `base.py` | `BaseService`: settings handle, logger, response-envelope builder | real |
| `health_service.py` | Uptime and dependency reporting | **real** |
| `conversation_service.py` | Conversation → requirements, action items, scope risks | placeholder |
| `contract_service.py` | Contract → clauses, parties, scope baseline; scope comparison | placeholder |
| `quotation_service.py` | Scope items → effort and cost estimate | placeholder |

## Contract with the API layer

Each service exposes a `get_<name>_service()` provider wired into the routers
with `Depends(...)`. Two consequences worth keeping:

- **Tests** swap implementations via `app.dependency_overrides[...]` without
  monkeypatching.
- **Real implementations** replace method *bodies* only. Signatures and return
  types are the contract the API layer depends on.

## Implementing a real service

1. Keep the existing method signature and return type.
2. Add the provider SDK to `requirements.txt`.
3. Read credentials from `self.settings` — never `os.environ` directly.
4. Build the envelope with `self.build_meta(placeholder=False, model=...)`.
5. Wrap provider failures in `UpstreamServiceError` from `app.core.exceptions`
   so the caller still receives the standard error envelope.
6. Add unit tests that exercise the service directly, without the HTTP layer.

## Conventions

- Services are `async`. Use async provider clients; offload blocking CPU work
  to a thread or a worker rather than blocking the event loop.
- Services raise `AppError` subclasses. They never return `JSONResponse` and
  never import from `app.api`.
- Log with `extra={...}` for structured fields. Never log credentials, full
  transcripts or contract bodies.
