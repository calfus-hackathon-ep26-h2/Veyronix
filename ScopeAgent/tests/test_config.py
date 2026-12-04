"""Configuration parsing tests.

`CORS_ORIGINS` is a list field fed from a plain environment string. Without
`NoDecode` on the field, pydantic-settings tries to JSON-decode it first and
startup fails with the documented comma-separated form - so these are
regression tests, not trivia.
"""

from __future__ import annotations

import pytest

from app.core.config import Settings


@pytest.fixture(autouse=True)
def _clean_environment(monkeypatch: pytest.MonkeyPatch) -> None:
    """Defaults must be judged without variables other test suites export."""
    for name in ("APP_ENV", "DATABASE_URL", "AI_SERVICE_TOKEN", "LLM_PROVIDER", "LLM_API_KEY", "STT_PROVIDER",
                 "JOBS_WORKER_ENABLED", "STORAGE_LOCAL_ROOT", "CORS_ORIGINS", "LOG_LEVEL"):
        monkeypatch.delenv(name, raising=False)


class TestCorsOriginsParsing:
    def test_accepts_comma_separated_string(self, monkeypatch) -> None:
        monkeypatch.setenv(
            "CORS_ORIGINS", "http://localhost:3000, http://localhost:8080"
        )
        assert Settings(_env_file=None).cors_origins == [
            "http://localhost:3000",
            "http://localhost:8080",
        ]

    def test_accepts_single_value(self, monkeypatch) -> None:
        monkeypatch.setenv("CORS_ORIGINS", "*")
        assert Settings(_env_file=None).cors_origins == ["*"]

    def test_accepts_json_array(self, monkeypatch) -> None:
        monkeypatch.setenv("CORS_ORIGINS", '["http://a.test","http://b.test"]')
        assert Settings(_env_file=None).cors_origins == [
            "http://a.test",
            "http://b.test",
        ]

    def test_empty_string_yields_no_origins(self, monkeypatch) -> None:
        monkeypatch.setenv("CORS_ORIGINS", "")
        assert Settings(_env_file=None).cors_origins == []


class TestDefaults:
    def test_service_starts_without_any_configuration(self) -> None:
        """No .env, no env vars: every optional integration is simply absent."""
        settings = Settings(_env_file=None)

        assert settings.app_env == "local"
        assert settings.api_v1_prefix == "/api/v1"
        assert settings.llm_api_key is None
        assert settings.database_url is None
        assert settings.configured_integrations() == {
            "llm": False,
            "speech_to_text": False,
            "database": False,
            "embeddings": True,  # deterministic hashing embedder needs nothing
        }
        assert settings.llm_provider == "none"
        assert settings.service_token_required is False

    def test_log_level_is_normalised(self, monkeypatch) -> None:
        monkeypatch.setenv("LOG_LEVEL", "debug")
        assert Settings(_env_file=None).log_level == "DEBUG"

    def test_invalid_log_level_is_rejected(self, monkeypatch) -> None:
        monkeypatch.setenv("LOG_LEVEL", "verbose")
        with pytest.raises(ValueError):
            Settings(_env_file=None)

    def test_integrations_reported_when_configured(self, monkeypatch) -> None:
        monkeypatch.setenv("LLM_PROVIDER", "anthropic")
        monkeypatch.setenv("LLM_API_KEY", "placeholder-not-a-real-key")
        assert Settings(_env_file=None).configured_integrations()["llm"] is True

    def test_key_without_provider_is_not_an_integration(self, monkeypatch) -> None:
        monkeypatch.setenv("LLM_API_KEY", "placeholder-not-a-real-key")
        assert Settings(_env_file=None).configured_integrations()["llm"] is False

    def test_service_token_required_outside_local(self, monkeypatch) -> None:
        monkeypatch.setenv("APP_ENV", "production")
        assert Settings(_env_file=None).service_token_required is True
