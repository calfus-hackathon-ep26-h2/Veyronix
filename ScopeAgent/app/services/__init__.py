"""Business-logic layer.

Routers stay thin: they validate input and delegate here. All AI orchestration
(prompting, provider calls, retries, post-processing) belongs in this package
so it can be unit-tested without an HTTP client.
"""
