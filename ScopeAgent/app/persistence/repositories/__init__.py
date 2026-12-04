"""Repositories. Every read takes a RequestContext and filters by tenant and
workspace in SQL, so cross-tenant access cannot happen by omission."""
