<div align="center">

# 🧱 ScopeCore

### Part of `[ • ]` Hold**My**Scope

*The foundation is poured. The building comes later.* 🏗️

![Python](https://img.shields.io/badge/Python-3.12-0F1B2D?style=for-the-badge&logo=python&logoColor=FF6B2C)
![FastAPI](https://img.shields.io/badge/FastAPI-0F1B2D?style=for-the-badge&logo=fastapi&logoColor=FF6B2C)
![uv](https://img.shields.io/badge/uv-ready-FF6B2C?style=for-the-badge)

</div>

---

## 👀 What's here

A tiny FastAPI service with two endpoints. It does nothing useful yet, and that's on purpose.

| Endpoint | Returns |
|---|---|
| `GET /health` | `{"status": "ok", "service": "ScopeCore"}` |
| `GET /version` | version, environment and server time |

## ⚡ Run it

```bash
uv sync
uv run uvicorn app.main:app --reload    # → http://localhost:8000/docs
uv run pytest
```

## 🗂️ Layout

```
app/
  main.py     app factory + routes
  config.py   settings from the environment
tests/
```

---

<div align="center">

*Hold on.* ✋ `[ • ]`

</div>
