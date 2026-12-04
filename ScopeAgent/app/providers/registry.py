"""Builds providers from configuration. The single place providers are chosen.

Tests and evaluation scripts swap implementations with :func:`override`.
"""

from __future__ import annotations

from functools import lru_cache
from typing import Any

from app.core.config import get_settings
from app.core.exceptions import DependencyUnavailableError
from app.providers.embeddings import EmbeddingProvider, FastEmbedEmbedder, HashingEmbedder, OpenAIEmbedder
from app.providers.llm import AnthropicProvider, LLMProvider, NoLLMProvider, OpenAIProvider
from app.providers.ocr import NoOCRProvider, OCRProvider, RapidOCRProvider, TesseractProvider
from app.providers.stt import FasterWhisperSTT, NoSTTProvider, OpenAISTT, STTProvider

_overrides: dict[str, Any] = {}

DEFAULT_LLM_MODELS = {"anthropic": "claude-sonnet-5-5", "openai": "gpt-4.1-mini"}
DEFAULT_LLM_URLS = {"anthropic": "https://api.anthropic.com", "openai": "https://api.openai.com/v1"}


def override(kind: str, provider: Any | None) -> None:
    """Replace a provider (``llm``, ``embeddings``, ``stt``, ``ocr``); None restores config."""
    if provider is None:
        _overrides.pop(kind, None)
    else:
        _overrides[kind] = provider


def _secret(value: Any) -> str | None:
    return value.get_secret_value() if value is not None else None


@lru_cache
def _configured_llm() -> LLMProvider:
    s = get_settings()
    if s.llm_provider == "none":
        return NoLLMProvider()
    key = _secret(s.llm_api_key)
    if not key:
        raise DependencyUnavailableError(f"LLM_PROVIDER={s.llm_provider} requires LLM_API_KEY.")
    cls = AnthropicProvider if s.llm_provider == "anthropic" else OpenAIProvider
    return cls(
        api_key=key,
        model=s.llm_model or DEFAULT_LLM_MODELS[s.llm_provider],
        base_url=s.llm_base_url or DEFAULT_LLM_URLS[s.llm_provider],
        timeout=s.llm_timeout_seconds,
        max_retries=s.llm_max_retries,
    )


@lru_cache
def _configured_embedder() -> EmbeddingProvider:
    s = get_settings()
    if s.embedding_provider == "fastembed":
        return FastEmbedEmbedder(s.embedding_model)
    if s.embedding_provider == "openai":
        key = _secret(s.embedding_api_key) or _secret(s.llm_api_key)
        if not key:
            raise DependencyUnavailableError("EMBEDDING_PROVIDER=openai requires EMBEDDING_API_KEY.")
        return OpenAIEmbedder(key, s.embedding_model)
    return HashingEmbedder()


@lru_cache
def _configured_stt() -> STTProvider:
    s = get_settings()
    if s.stt_provider == "faster_whisper":
        return FasterWhisperSTT(s.stt_model)
    if s.stt_provider == "openai":
        key = _secret(s.stt_api_key)
        if not key:
            raise DependencyUnavailableError("STT_PROVIDER=openai requires STT_API_KEY.")
        return OpenAISTT(key, s.stt_model)
    return NoSTTProvider()


@lru_cache
def _configured_ocr() -> OCRProvider:
    choice = get_settings().ocr_provider
    candidates: list[OCRProvider] = []
    if choice in ("auto", "rapidocr"):
        candidates.append(RapidOCRProvider())
    if choice in ("auto", "tesseract"):
        candidates.append(TesseractProvider())
    for provider in candidates:
        if provider.available:
            return provider
    return NoOCRProvider()


def get_llm() -> LLMProvider:
    return _overrides.get("llm") or _configured_llm()


def get_embedder() -> EmbeddingProvider:
    return _overrides.get("embeddings") or _configured_embedder()


def get_stt() -> STTProvider:
    return _overrides.get("stt") or _configured_stt()


def get_ocr() -> OCRProvider:
    return _overrides.get("ocr") or _configured_ocr()


def reset() -> None:
    _overrides.clear()
    for fn in (_configured_llm, _configured_embedder, _configured_stt, _configured_ocr):
        fn.cache_clear()
