"""Embedding providers. All emit EMBEDDING_DIMENSIONS-wide, L2-normalised vectors.

* ``hashing``   - deterministic feature-hashing embedder. No model download, no
  key, identical output everywhere; captures lexical and sub-word similarity,
  not deep semantics. Default so the service and tests run offline.
* ``fastembed`` - local ONNX semantic model (BAAI/bge-small-en-v1.5, 384-d).
* ``openai``    - text-embedding-3-small truncated to 384 dimensions.

Changing provider changes the vector space: re-embed existing chunks (the
``embedding_model`` column records which model produced each vector).
"""

from __future__ import annotations

import hashlib
import math
import re
from functools import cached_property
from typing import Protocol

import httpx

from app.core.config import EMBEDDING_DIMENSIONS, PROJECT_ROOT
from app.core.exceptions import DependencyUnavailableError, UpstreamServiceError

_WORD = re.compile(r"[a-z0-9]+")
_STOP = frozenset(
    "a an the and or of to in on for by with at from as is are was were be been this that these those "
    "it its shall will would should may can could which who whom whose any all each such per into than "
    "then there here our we you your they their them i me my do does did".split()
)


class EmbeddingProvider(Protocol):
    name: str
    dimensions: int

    def embed(self, texts: list[str]) -> list[list[float]]: ...


def _stem(word: str) -> str:
    for suffix in ("ations", "ation", "ments", "ment", "ings", "ing", "ies", "ed", "es", "ly", "s"):
        if len(word) > len(suffix) + 3 and word.endswith(suffix):
            return word[: -len(suffix)]
    return word


def tokenize(text: str) -> list[str]:
    return [_stem(w) for w in _WORD.findall(text.lower()) if w not in _STOP]


class HashingEmbedder:
    name = "hashing-v1"
    dimensions = EMBEDDING_DIMENSIONS

    def _features(self, text: str) -> dict[str, float]:
        tokens = tokenize(text)
        feats: dict[str, float] = {}
        for tok in tokens:
            feats["w:" + tok] = feats.get("w:" + tok, 0.0) + 1.0
            padded = f"#{tok}#"
            for i in range(len(padded) - 3):
                key = "c:" + padded[i : i + 4]
                feats[key] = feats.get(key, 0.0) + 0.25
        for a, b in zip(tokens, tokens[1:]):
            key = f"b:{a}_{b}"
            feats[key] = feats.get(key, 0.0) + 0.5
        return feats

    def embed_one(self, text: str) -> list[float]:
        vec = [0.0] * self.dimensions
        for feat, weight in self._features(text).items():
            digest = hashlib.blake2b(feat.encode(), digest_size=8).digest()
            idx = int.from_bytes(digest[:4], "little") % self.dimensions
            sign = 1.0 if digest[4] & 1 else -1.0
            vec[idx] += sign * (1.0 + math.log(weight)) if weight >= 1 else sign * weight
        norm = math.sqrt(sum(v * v for v in vec)) or 1.0
        return [v / norm for v in vec]

    def embed(self, texts: list[str]) -> list[list[float]]:
        return [self.embed_one(t) for t in texts]


class FastEmbedEmbedder:
    name = "fastembed:BAAI/bge-small-en-v1.5"
    dimensions = EMBEDDING_DIMENSIONS

    def __init__(self, model: str | None = None) -> None:
        self.model_name = model or "BAAI/bge-small-en-v1.5"
        self.name = f"fastembed:{self.model_name}"

    @cached_property
    def _model(self):  # type: ignore[no-untyped-def]
        try:
            from fastembed import TextEmbedding
        except ImportError as exc:  # pragma: no cover - optional extra
            raise DependencyUnavailableError("Install the 'embeddings' extra for fastembed.") from exc
        return TextEmbedding(self.model_name, cache_dir=str(PROJECT_ROOT / ".local" / "models"))

    def embed(self, texts: list[str]) -> list[list[float]]:
        vectors = [list(map(float, v)) for v in self._model.embed(texts)]
        if vectors and len(vectors[0]) != self.dimensions:
            raise DependencyUnavailableError(
                f"Embedding model {self.model_name} emits {len(vectors[0])} dimensions; {self.dimensions} required."
            )
        return vectors


class OpenAIEmbedder:
    dimensions = EMBEDDING_DIMENSIONS

    def __init__(self, api_key: str, model: str | None = None, base_url: str = "https://api.openai.com/v1") -> None:
        self.api_key = api_key
        self.model = model or "text-embedding-3-small"
        self.name = f"openai:{self.model}:{self.dimensions}"
        self.base_url = base_url.rstrip("/")

    def embed(self, texts: list[str]) -> list[list[float]]:
        try:
            response = httpx.post(
                f"{self.base_url}/embeddings",
                headers={"authorization": f"Bearer {self.api_key}"},
                json={"model": self.model, "input": texts, "dimensions": self.dimensions},
                timeout=60,
            )
            response.raise_for_status()
        except httpx.HTTPError as exc:
            raise UpstreamServiceError("Embedding request failed", details={"error": str(exc)}) from exc
        data = sorted(response.json()["data"], key=lambda d: d["index"])
        return [d["embedding"] for d in data]
