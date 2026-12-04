<div align="center">

# 🧠 ScopeAgent

### Part of `[ • ]` Hold**My**Scope

*It's thinking. Give it a minute.* 🤔

![Python](https://img.shields.io/badge/Python-3.12-0F1B2D?style=for-the-badge&logo=python&logoColor=FF6B2C)
![FastAPI](https://img.shields.io/badge/FastAPI-0F1B2D?style=for-the-badge&logo=fastapi&logoColor=FF6B2C)
![uv](https://img.shields.io/badge/uv-ready-FF6B2C?style=for-the-badge)

</div>

---

## 👀 What's here

A tiny FastAPI service. For now it can say hello and count words. 🙃

| Endpoint | Returns |
|---|---|
| `GET /health` | `{"status": "ok", "service": "ScopeAgent"}` |
| `POST /api/v1/text/stats` | your text with whitespace tidied, plus character, word and line counts |

```bash
curl -s localhost:8001/api/v1/text/stats \
  -H 'Content-Type: application/json' \
  -d '{"text": "  Hello   world  "}'
# {"tidy":"Hello world","stats":{"characters":17,"words":2,"lines":1}}
```

## ⚡ Run it

```bash
uv sync
uv run uvicorn app.main:app --reload --port 8001   # → http://localhost:8001/docs
uv run pytest
```

## 🗂️ Layout

```
app/
  main.py     app factory + routes
  text.py     whitespace tidy + text stats
  config.py   settings from the environment
tests/
```

---

<div align="center">

*Hold on.* ✋ `[ • ]`

</div>
