"""Content sniffing. Magic bytes win over file extensions, which win over MIME."""

from __future__ import annotations

import io
import zipfile
from pathlib import PurePath

from app.domain.documents import InputType

_EXT = {
    ".pdf": InputType.PDF,
    ".docx": InputType.DOCX,
    ".txt": InputType.TXT,
    ".md": InputType.TXT,
    ".csv": InputType.TXT,
    ".png": InputType.IMAGE,
    ".jpg": InputType.IMAGE,
    ".jpeg": InputType.IMAGE,
    ".tif": InputType.IMAGE,
    ".tiff": InputType.IMAGE,
    ".webp": InputType.IMAGE,
    ".bmp": InputType.IMAGE,
    ".wav": InputType.AUDIO,
    ".mp3": InputType.AUDIO,
    ".m4a": InputType.AUDIO,
    ".aac": InputType.AUDIO,
    ".ogg": InputType.AUDIO,
    ".oga": InputType.AUDIO,
    ".opus": InputType.AUDIO,
    ".flac": InputType.AUDIO,
    ".webm": InputType.AUDIO,
    ".aiff": InputType.AUDIO,
    ".aif": InputType.AUDIO,
}


def sniff(content: bytes, filename: str | None = None, mime_type: str | None = None) -> InputType | None:
    head = content[:16]
    if head.startswith(b"%PDF"):
        return InputType.PDF
    if head.startswith(b"PK\x03\x04"):
        try:
            with zipfile.ZipFile(io.BytesIO(content)) as zf:
                if "word/document.xml" in zf.namelist():
                    return InputType.DOCX
        except zipfile.BadZipFile:
            pass
        return None
    if head.startswith((b"\x89PNG", b"\xff\xd8\xff", b"II*\x00", b"MM\x00*", b"BM")) or (
        head[:4] == b"RIFF" and content[8:12] == b"WEBP"
    ):
        return InputType.IMAGE
    if (
        (head[:4] == b"RIFF" and content[8:12] == b"WAVE")
        or head.startswith((b"ID3", b"OggS", b"fLaC", b"\x1aE\xdf\xa3"))
        or (head[:4] == b"FORM" and content[8:12] in (b"AIFF", b"AIFC"))
        or content[4:8] == b"ftyp"
        or (len(head) > 1 and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0)
    ):
        return InputType.AUDIO
    if filename:
        ext = PurePath(filename).suffix.lower()
        if ext in _EXT:
            return _EXT[ext]
    if mime_type:
        major = mime_type.split("/")[0]
        if major == "audio":
            return InputType.AUDIO
        if major == "image":
            return InputType.IMAGE
        if mime_type == "application/pdf":
            return InputType.PDF
    try:
        content.decode("utf-8")
        return InputType.TXT
    except UnicodeDecodeError:
        return None
