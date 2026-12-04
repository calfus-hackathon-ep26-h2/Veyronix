"""Domain models: framework-free Pydantic types shared by every component.

Nothing here performs I/O. API schemas, persistence and AI components all speak
these types, which keeps the components independently testable.
"""
