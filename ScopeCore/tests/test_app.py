from fastapi.testclient import TestClient

from app.main import create_app

client = TestClient(create_app())


def test_health() -> None:
    assert client.get("/health").json()["status"] == "ok"


def test_version() -> None:
    body = client.get("/version").json()
    assert body["version"] == "0.0.1"
    assert body["environment"]
