"""Speech-to-text providers. Output: timestamped (optionally speaker-tagged) segments."""

from __future__ import annotations

from dataclasses import dataclass, field
from functools import cached_property
from pathlib import Path
from typing import Protocol

import httpx

from app.core.config import PROJECT_ROOT
from app.core.exceptions import DependencyUnavailableError, UpstreamServiceError


@dataclass
class TranscriptSegment:
    start_ms: int
    end_ms: int
    text: str
    confidence: float = 0.8
    speaker: str | None = None


@dataclass
class Transcript:
    segments: list[TranscriptSegment]
    language: str | None = None
    duration_ms: int | None = None
    engine: str = "unknown"
    warnings: list[str] = field(default_factory=list)


class STTProvider(Protocol):
    name: str

    @property
    def available(self) -> bool: ...

    def transcribe(self, path: Path) -> Transcript: ...


class NoSTTProvider:
    name = "none"

    @property
    def available(self) -> bool:
        return False

    def transcribe(self, path: Path) -> Transcript:
        raise DependencyUnavailableError(
            "No speech-to-text provider is configured (set STT_PROVIDER).",
            details={"dependency": "speech_to_text"},
        )


class FasterWhisperSTT:
    """Local Whisper via CTranslate2. Decodes audio with bundled PyAV (no ffmpeg)."""

    def __init__(self, model: str | None = None) -> None:
        self.model_name = model or "base.en"
        self.name = f"faster-whisper:{self.model_name}"

    @property
    def available(self) -> bool:
        try:
            import faster_whisper  # noqa: F401
        except ImportError:
            return False
        return True

    @cached_property
    def _model(self):  # type: ignore[no-untyped-def]
        try:
            from faster_whisper import WhisperModel
        except ImportError as exc:  # pragma: no cover - optional extra
            raise DependencyUnavailableError("Install the 'audio' extra for faster-whisper.") from exc
        return WhisperModel(
            self.model_name, device="cpu", compute_type="int8",
            download_root=str(PROJECT_ROOT / ".local" / "models"),
        )

    @staticmethod
    def decode(path: Path):  # type: ignore[no-untyped-def]
        """Decode any container/codec to 16 kHz mono float32 with PyAV (bundled ffmpeg).

        Done here rather than inside faster-whisper so the service does not
        depend on faster-whisper's PyAV call signature, which differs between
        PyAV releases.
        """
        import av
        import numpy as np

        from app.core.exceptions import ProcessingError

        try:
            container = av.open(str(path))
        except Exception as exc:  # av raises format-specific error types
            raise ProcessingError("The audio file could not be decoded.") from exc
        resampler = av.AudioResampler(format="s16", layout="mono", rate=16000)
        chunks = []
        with container:
            for frame in container.decode(audio=0):
                for out in resampler.resample(frame):
                    chunks.append(out.to_ndarray().reshape(-1))
            for out in resampler.resample(None):
                chunks.append(out.to_ndarray().reshape(-1))
        if not chunks:
            raise ProcessingError("The audio file contains no audio samples.")
        return np.concatenate(chunks).astype(np.float32) / 32768.0

    def transcribe(self, path: Path) -> Transcript:
        import math

        audio = self.decode(path)
        segments_iter, info = self._model.transcribe(audio, beam_size=1, vad_filter=False, language="en" if self.model_name.endswith(".en") else None)
        segments = [
            TranscriptSegment(
                start_ms=int(seg.start * 1000),
                end_ms=int(seg.end * 1000),
                text=seg.text.strip(),
                # avg_logprob is a log-probability; map to a 0..1 indicator.
                confidence=max(0.0, min(1.0, math.exp(seg.avg_logprob))),
            )
            for seg in segments_iter
            if seg.text.strip()
        ]
        return Transcript(
            segments=segments,
            language=info.language,
            duration_ms=int(info.duration * 1000),
            engine=self.name,
        )


class OpenAISTT:
    def __init__(self, api_key: str, model: str | None = None, base_url: str = "https://api.openai.com/v1") -> None:
        self.api_key = api_key
        self.model = model or "whisper-1"
        self.name = f"openai:{self.model}"
        self.base_url = base_url.rstrip("/")

    @property
    def available(self) -> bool:
        return True

    def transcribe(self, path: Path) -> Transcript:
        try:
            with path.open("rb") as fh:
                response = httpx.post(
                    f"{self.base_url}/audio/transcriptions",
                    headers={"authorization": f"Bearer {self.api_key}"},
                    data={"model": self.model, "response_format": "verbose_json"},
                    files={"file": (path.name, fh)},
                    timeout=300,
                )
            response.raise_for_status()
        except httpx.HTTPError as exc:
            raise UpstreamServiceError("Transcription request failed", details={"error": str(exc)}) from exc
        data = response.json()
        segments = [
            TranscriptSegment(int(s["start"] * 1000), int(s["end"] * 1000), s["text"].strip())
            for s in data.get("segments", [])
            if s.get("text", "").strip()
        ] or [TranscriptSegment(0, 0, data.get("text", "").strip())]
        return Transcript(
            segments=segments,
            language=data.get("language"),
            duration_ms=int(float(data.get("duration", 0)) * 1000) or None,
            engine=self.name,
        )
