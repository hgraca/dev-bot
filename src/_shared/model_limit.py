#!/usr/bin/env python3
"""Resolve what opencode's model catalog knows about a model.

The catalog is the only authoritative source of a limit or a price on this
machine; when a model is absent the caller must report "unknown" rather than
invent a number.
"""
from __future__ import annotations

import json
import os
from functools import lru_cache

CATALOG_ENV = "OPENCODE_MODELS_JSON"


def catalog_path(path=None):
    if path:
        return os.path.expanduser(path)
    configured = os.environ.get(CATALOG_ENV)
    if configured:
        return os.path.expanduser(configured)
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    return os.path.join(cache, "opencode", "models.json")


@lru_cache(maxsize=8)
def _models_by_provider(resolved_path):
    """The catalog's ``provider -> models`` map, or ``None``.

    The catalog is ~7 MB and 300+ providers, and a caller that prices every
    message of a month-long session would otherwise re-parse it per message.
    Keyed on the resolved path, never on the caller's argument: caching under
    ``None`` froze the environment's answer for the rest of the process.
    """
    try:
        with open(resolved_path, encoding="utf-8") as fh:
            catalog = json.load(fh)
    except (OSError, ValueError):
        return None
    if not isinstance(catalog, dict):
        return None
    return {
        name: entry.get("models") or {}
        for name, entry in catalog.items()
        if isinstance(entry, dict)
    }


def _index(path=None):
    return _models_by_provider(catalog_path(path))


def _entry(provider, model, path=None):
    """The catalog entry for ``provider/model``, or ``None``."""
    if not model:
        return None
    models_by_provider = _index(path)
    if models_by_provider is None:
        return None

    exact = models_by_provider.get(provider, {}).get(model)
    if exact is not None:
        return exact

    # A differently-keyed entry for the same provider is still the same model;
    # the same id under another provider can be a different deployment with a
    # different window, so it is never used as a stand-in.
    canonical = f"{provider}/{model}"
    for entry in models_by_provider.get(provider, {}).values():
        if isinstance(entry, dict) and (
            entry.get("canonical_model_id") == canonical or entry.get("id") == model
        ):
            return entry
    for models in models_by_provider.values():
        for entry in models.values():
            if isinstance(entry, dict) and entry.get("canonical_model_id") == canonical:
                return entry
    return None


def _context_tokens(entry):
    limit = entry.get("limit") if isinstance(entry, dict) else None
    value = limit.get("context") if isinstance(limit, dict) else None
    return value if isinstance(value, int) and value > 0 else None


def resolve(provider, model, path=None):
    """Return the context limit for ``provider/model``, or ``None``."""
    return _context_tokens(_entry(provider, model, path))


def cost_rates(provider, model, path=None):
    """Return the catalogue's per-million rates for a model, or ``None``.

    Keys follow the catalog's own vocabulary — ``input``, ``output``,
    ``reasoning``, ``cache_read``, ``cache_write``. A published zero is kept:
    it says that kind of token is free, and dropping it would charge those
    tokens at another rate. Only a model with no prices at all — no ``cost``
    block — yields none, so a caller can tell "free" from "unknown".
    """
    entry = _entry(provider, model, path)
    cost = entry.get("cost") if isinstance(entry, dict) else None
    if not isinstance(cost, dict):
        return None
    rates = {
        key: float(value)
        for key, value in cost.items()
        if isinstance(value, (int, float)) and not isinstance(value, bool)
    }
    return rates or None
