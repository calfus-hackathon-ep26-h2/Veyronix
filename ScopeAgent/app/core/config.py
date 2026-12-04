"""Centralised application configuration.

Only this module reads the environment. Everything else calls
:func:`get_settings`. Every field has a safe local default: the service boots,
serves ``/health`` and ``/docs`` and runs the deterministic analysis pipeline
with no API keys and no ``.env`` file.
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Annotated, Literal

from pydantic import Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

AppEnv = Literal["local", "dev", "test", "staging", "production"]
LogFormat = Literal["console", "json"]
LLMProviderName = Literal["none", "anthropic", "openai"]
EmbeddingProviderName = Literal["hashing", "fastembed", "openai"]
STTProviderName = Literal["none", "faster_whisper", "openai"]
OCRProviderName = Literal["auto", "rapidocr", "tesseract", "none"]

PROJECT_ROOT = Path(__file__).resolve().parents[2]

#: The vector column width is fixed by the database migration. Every embedding
#: provider must emit exactly this many dimensions.
EMBEDDING_DIMENSIONS = 384


class Settings(BaseSettings):
    """Typed, validated view of the process environment."""

    model_config = SettingsConfigDict(
        env_file=".env", env_file_encoding="utf-8", case_sensitive=False, extra="ignore",
        env_ignore_empty=True,  # "KEY=" in .env means "not set", not an empty secret
    )

    # --- Application ------------------------------------------------------
    app_name: str = "HoldMyScope AI Service"
    app_version: str = "0.2.0"
    app_env: AppEnv = "local"
    app_host: str = "0.0.0.0"
    app_port: int = 8000
    debug: bool = True

    # --- Logging ----------------------------------------------------------
    log_level: str = "INFO"
    log_format: LogFormat = "console"

    # --- API --------------------------------------------------------------
    api_v1_prefix: str = "/api/v1"
    cors_origins: Annotated[list[str], NoDecode] = Field(default_factory=list)
    max_inline_payload_mb: int = 25

    # --- Service-to-service authentication --------------------------------
    # The backend authenticates end users. This token only proves that a call
    # came from the backend. Required outside local/test environments.
    ai_service_token: SecretStr | None = None

    # --- Database ---------------------------------------------------------
    database_url: str | None = None
    database_pool_size: int = 5
    database_echo: bool = False

    # --- Object storage (read-only access to backend-owned files) ---------
    storage_backend: Literal["local"] = "local"
    storage_local_root: Path = PROJECT_ROOT / ".local" / "object-store"

    # --- LLM --------------------------------------------------------------
    llm_provider: LLMProviderName = "none"
    llm_api_key: SecretStr | None = None
    llm_model: str | None = None
    llm_base_url: str | None = None
    llm_timeout_seconds: float = 60.0
    llm_max_retries: int = 2
    llm_max_context_chars: int = 60_000

    # --- Embeddings -------------------------------------------------------
    embedding_provider: EmbeddingProviderName = "hashing"
    embedding_model: str | None = None
    embedding_api_key: SecretStr | None = None

    # --- Speech-to-text ---------------------------------------------------
    stt_provider: STTProviderName = "none"
    stt_model: str | None = None
    stt_api_key: SecretStr | None = None

    # --- OCR --------------------------------------------------------------
    ocr_provider: OCRProviderName = "auto"
    ocr_min_text_chars_per_page: int = 25

    # --- Background jobs --------------------------------------------------
    jobs_worker_enabled: bool = True
    jobs_poll_interval_seconds: float = 1.0
    jobs_max_attempts: int = 3
    # Inputs at or above this size are processed asynchronously in "auto" mode.
    async_threshold_bytes: int = 2 * 1024 * 1024

    # --- Domain policy ----------------------------------------------------
    # Proposed changes whose absolute financial impact exceeds this share of
    # the contract value are flagged for additional financial sign-off.
    significant_change_ratio: float = 0.10

    # --- Validators -------------------------------------------------------
    @field_validator("cors_origins", mode="before")
    @classmethod
    def _split_cors_origins(cls, value: object) -> object:
        if isinstance(value, str):
            stripped = value.strip()
            if not stripped:
                return []
            if stripped.startswith("["):
                return json.loads(stripped)
            return [o.strip() for o in stripped.split(",") if o.strip()]
        return value

    @field_validator("log_level", mode="before")
    @classmethod
    def _normalise_log_level(cls, value: object) -> object:
        if isinstance(value, str):
            level = value.strip().upper()
            if level not in {"DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"}:
                raise ValueError("LOG_LEVEL must be DEBUG, INFO, WARNING, ERROR or CRITICAL")
            return level
        return value

    # --- Derived ----------------------------------------------------------
    @property
    def is_production(self) -> bool:
        return self.app_env == "production"

    @property
    def service_token_required(self) -> bool:
        """Local and test runs may omit the token; every other env must set it."""
        return self.app_env not in {"local", "test"} or self.ai_service_token is not None

    @property
    def docs_url(self) -> str:
        return "/docs"

    def configured_integrations(self) -> dict[str, bool]:
        """Which optional integrations are configured (never their values)."""
        return {
            "database": bool(self.database_url),
            "llm": self.llm_provider != "none" and self.llm_api_key is not None,
            "speech_to_text": self.stt_provider != "none",
            "embeddings": True,  # the hashing embedder always works
        }


@lru_cache
def get_settings() -> Settings:
    return Settings()
