"""Contract tests for the scaffolded AI endpoints.

These assert the *shape* of the API and its input validation - the parts that
are final. They deliberately do not assert placeholder content, so they keep
passing when the real implementations land.
"""

from __future__ import annotations

from fastapi.testclient import TestClient


def _assert_placeholder_envelope(body: dict) -> None:
    meta = body["meta"]
    assert meta["placeholder"] is True
    assert meta["status"] == "placeholder"
    assert meta["request_id"]
    assert body["data"] is not None


class TestConversationAnalyze:
    ENDPOINT = "/api/v1/conversation/analyze"

    def test_accepts_plain_transcript(self, client: TestClient) -> None:
        response = client.post(
            self.ENDPOINT,
            json={
                "conversation_id": "conv-1",
                "channel": "meeting",
                "transcript": "Client asked for an extra reporting dashboard.",
            },
        )
        assert response.status_code == 200

        body = response.json()
        _assert_placeholder_envelope(body)
        assert body["data"]["conversation_id"] == "conv-1"

    def test_accepts_speaker_turns(self, client: TestClient) -> None:
        response = client.post(
            self.ENDPOINT,
            json={
                "turns": [
                    {"speaker": "Client", "text": "Can we also get SSO?"},
                    {"speaker": "PM", "text": "That is outside the current SOW."},
                ]
            },
        )
        assert response.status_code == 200
        assert response.json()["data"]["turn_count"] == 2

    def test_rejects_missing_content(self, client: TestClient) -> None:
        response = client.post(self.ENDPOINT, json={"channel": "call"})
        assert response.status_code == 422
        assert response.json()["error"]["code"] == "VALIDATION_ERROR"

    def test_rejects_unknown_field(self, client: TestClient) -> None:
        response = client.post(
            self.ENDPOINT, json={"transcript": "hello", "not_a_field": 1}
        )
        assert response.status_code == 422


class TestQuotationEstimate:
    ENDPOINT = "/api/v1/quotations/estimate"

    def test_returns_internally_consistent_totals(self, client: TestClient) -> None:
        response = client.post(
            self.ENDPOINT,
            json={
                "currency": "USD",
                "contingency_percent": 10,
                "line_items": [
                    {"description": "Build SSO integration", "complexity": "high"},
                    {"description": "Write migration docs", "complexity": "low"},
                ],
            },
        )
        assert response.status_code == 200

        data = response.json()["data"]
        _assert_placeholder_envelope(response.json())
        assert len(data["line_items"]) == 2
        assert data["total_hours"] == sum(
            item["estimated_hours"] for item in data["line_items"]
        )
        assert float(data["total_amount"]) == float(data["subtotal"]) + float(
            data["contingency_amount"]
        )

    def test_rejects_empty_line_items(self, client: TestClient) -> None:
        assert client.post(self.ENDPOINT, json={"line_items": []}).status_code == 422

    def test_rejects_out_of_range_contingency(self, client: TestClient) -> None:
        response = client.post(
            self.ENDPOINT,
            json={
                "contingency_percent": 150,
                "line_items": [{"description": "Some work"}],
            },
        )
        assert response.status_code == 422
