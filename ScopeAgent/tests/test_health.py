"""Health endpoint and documentation availability tests.

These are the scaffold's definition of done: the service boots with no
configuration, reports healthy, and publishes its OpenAPI contract.
"""

from __future__ import annotations

from fastapi.testclient import TestClient


class TestHealthEndpoint:
    """``GET /api/v1/health``."""

    def test_returns_200(self, client: TestClient) -> None:
        assert client.get("/api/v1/health").status_code == 200

    def test_reports_ok_with_service_information(self, client: TestClient) -> None:
        body = client.get("/api/v1/health").json()

        assert body["status"] == "ok"
        assert body["service"]
        assert body["version"]
        assert body["environment"]
        assert body["uptime_seconds"] >= 0
        assert body["docs_url"] == "/docs"
        assert body["openapi_url"] == "/openapi.json"
        assert body["timestamp"]

    def test_reports_optional_dependencies(self, client: TestClient) -> None:
        """Unconfigured integrations are reported, not treated as failures."""
        body = client.get("/api/v1/health").json()
        names = {dep["name"] for dep in body["dependencies"]}

        assert names == {"llm", "speech_to_text", "database", "embeddings"}
        for dep in body["dependencies"]:
            assert dep["state"] in {"ok", "not_configured"}
            assert isinstance(dep["configured"], bool)

    def test_echoes_correlation_id(self, client: TestClient) -> None:
        response = client.get(
            "/api/v1/health", headers={"X-Request-ID": "test-correlation-id"}
        )
        assert response.headers["X-Request-ID"] == "test-correlation-id"
        assert "X-Process-Time-Ms" in response.headers

    def test_generates_correlation_id_when_absent(self, client: TestClient) -> None:
        response = client.get("/api/v1/health")
        assert response.headers.get("X-Request-ID")


class TestUnversionedHealthAlias:
    """``GET /health`` - the probe-friendly alias."""

    def test_returns_200(self, client: TestClient) -> None:
        assert client.get("/health").status_code == 200

    def test_matches_versioned_payload_shape(self, client: TestClient) -> None:
        alias = client.get("/health").json()
        versioned = client.get("/api/v1/health").json()
        assert alias.keys() == versioned.keys()
        assert alias["status"] == versioned["status"] == "ok"


class TestDocumentation:
    """Swagger UI and the OpenAPI document must be reachable."""

    def test_openapi_json_is_served(self, client: TestClient) -> None:
        response = client.get("/openapi.json")
        assert response.status_code == 200

        schema = response.json()
        assert schema["info"]["title"]
        assert "/api/v1/health" in schema["paths"]

    def test_swagger_ui_is_served(self, client: TestClient) -> None:
        response = client.get("/docs")
        assert response.status_code == 200
        assert "text/html" in response.headers["content-type"]

    def test_all_v1_endpoints_are_documented(self, client: TestClient) -> None:
        paths = client.get("/openapi.json").json()["paths"]
        for expected in (
            "/api/v1/health",
            "/api/v1/conversation/analyze",
            "/api/v1/quotations/estimate",
            "/api/v1/contracts/analyze",
            "/api/v1/contracts/input/process",
            "/api/v1/contracts/changes/propose",
            "/api/v1/contracts/changes/compare",
            "/api/v1/contracts/{contract_id}/analysis",
            "/api/v1/contracts/{contract_id}/changes",
            "/api/v1/jobs/{job_id}",
            "/health",
            "/ready",
        ):
            assert expected in paths, f"{expected} missing from OpenAPI document"

    def test_root_redirects_to_docs(self, client: TestClient) -> None:
        response = client.get("/", follow_redirects=False)
        assert response.status_code in (302, 307)
        assert response.headers["location"] == "/docs"


class TestErrorEnvelope:
    """Unknown routes use the same error envelope as everything else."""

    def test_unknown_route_returns_error_envelope(self, client: TestClient) -> None:
        response = client.get("/api/v1/does-not-exist")
        assert response.status_code == 404

        error = response.json()["error"]
        assert error["code"] == "HTTP_404"
        assert error["message"]
        assert error["request_id"]
