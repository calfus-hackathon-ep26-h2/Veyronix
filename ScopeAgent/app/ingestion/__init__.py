"""Universal input processing.

Every input - text, PDF, DOCX, image, scanned document, audio, transcript -
passes through exactly one adapter and comes out as a NormalizedDocument.
Downstream components only ever see NormalizedDocument, so supporting a new
format means writing one adapter and registering it; nothing else changes.
"""
