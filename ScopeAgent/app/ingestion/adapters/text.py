"""Plain text, .txt/.md files, and speaker-attributed transcripts."""

from __future__ import annotations

import re

from app.core.exceptions import ProcessingError
from app.domain.documents import InputType, NormalizedDocument, SegmentKind
from app.ingestion.base import DocumentBuilder, RawInput

#: "Speaker: text" or "[00:01:23] Speaker: text" lines in pasted transcripts.
_SPEAKER_LINE = re.compile(r"^(?:\[(?P<ts>\d{1,2}:\d{2}(?::\d{2})?)\]\s*)?(?P<speaker>[A-Z][\w .'-]{0,40}):\s+(?P<text>.+)$")


def _ts_to_ms(ts: str | None) -> int | None:
    if not ts:
        return None
    parts = [int(p) for p in ts.split(":")]
    while len(parts) < 3:
        parts.insert(0, 0)
    h, m, s = parts
    return ((h * 60 + m) * 60 + s) * 1000


class TextAdapter:
    name = "text.plain"
    version = "1.0"
    input_type = InputType.TEXT

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return raw.turns is None and (raw.text is not None or detected in (InputType.TXT, InputType.TEXT))

    def extract(self, raw: RawInput) -> NormalizedDocument:
        if raw.text is not None:
            text, input_type = raw.text, InputType.TEXT
        else:
            try:
                text = (raw.content or b"").decode("utf-8-sig")
            except UnicodeDecodeError as exc:
                raise ProcessingError("Text input is not valid UTF-8.") from exc
            input_type = InputType.TXT
        builder = DocumentBuilder()
        lines = text.splitlines()
        speaker_lines = sum(1 for l in lines if _SPEAKER_LINE.match(l.strip()))
        is_dialogue = speaker_lines >= 2 and speaker_lines >= 0.6 * max(1, sum(1 for l in lines if l.strip()))
        for line in lines:
            m = _SPEAKER_LINE.match(line.strip()) if is_dialogue else None
            if m:
                builder.add(
                    m.group("text"), SegmentKind.UTTERANCE, speaker=m.group("speaker").strip(),
                    start_ms=_ts_to_ms(m.group("ts")),
                )
            else:
                builder.add(line, SegmentKind.LINE)
        if not builder.segments:
            raise ProcessingError("The input contains no text.")
        return builder.build(raw, input_type, extractor=self.name, extractor_version=self.version, confidence=1.0)


class TranscriptAdapter:
    name = "transcript.turns"
    version = "1.0"
    input_type = InputType.TRANSCRIPT

    def can_handle(self, raw: RawInput, detected: InputType | None) -> bool:
        return raw.turns is not None

    def extract(self, raw: RawInput) -> NormalizedDocument:
        builder = DocumentBuilder()
        for turn in raw.turns or []:
            builder.add(turn.text, SegmentKind.UTTERANCE, speaker=turn.speaker, start_ms=turn.start_ms, end_ms=turn.end_ms)
        if not builder.segments:
            raise ProcessingError("The transcript contains no turns with text.")
        return builder.build(raw, InputType.TRANSCRIPT, extractor=self.name, extractor_version=self.version, confidence=1.0)
