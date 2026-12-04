from fastapi.testclient import TestClient

from app.main import create_app
from app.text import stats, tidy

client = TestClient(create_app())


def test_health() -> None:
    assert client.get("/health").json()["status"] == "ok"


def test_tidy_and_stats() -> None:
    assert tidy("  a   b \n c ") == "a b c"
    assert stats("one two\n\nthree") == {"characters": 14, "words": 3, "lines": 2}


def test_text_endpoint() -> None:
    body = client.post("/api/v1/text/stats", json={"text": "  Hello   world  "}).json()
    assert body["tidy"] == "Hello world"
    assert body["stats"]["words"] == 2
