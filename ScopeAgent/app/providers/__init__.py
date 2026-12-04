"""Model-provider abstraction.

Every external model capability - LLM, embeddings, speech-to-text, OCR - sits
behind a small interface with interchangeable implementations chosen by
configuration. No other module imports a vendor SDK or calls a vendor API.
"""
