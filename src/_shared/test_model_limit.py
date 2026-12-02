#!/usr/bin/env python3
"""Unit tests for the shared model-catalog resolver (window and rates)."""
import json
import os
import tempfile
import unittest
from unittest import mock

from model_limit import cost_rates, resolve

CATALOG = {
    "deepseek": {
        "models": {
            "deepseek-flash": {
                "id": "deepseek-flash",
                "canonical_model_id": "deepseek/deepseek-flash",
                "limit": {"context": 1048576, "output": 65536},
            }
        }
    },
    "anthropic": {
        "models": {
            "claude-opus-5-5": {
                "id": "claude-opus-5-5",
                "canonical_model_id": "anthropic/claude-opus-5-5",
                "limit": {"context": 1000000},
            }
        }
    },
}


class ResolveTest(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.catalog = os.path.join(self._dir.name, "models.json")
        with open(self.catalog, "w", encoding="utf-8") as fh:
            json.dump(CATALOG, fh)

    def tearDown(self):
        self._dir.cleanup()

    def test_exact_provider_and_model(self):
        self.assertEqual(resolve("deepseek", "deepseek-flash", self.catalog), 1048576)

    def test_same_id_under_another_provider_is_not_used(self):
        # Hosting the same id elsewhere can mean a different context window.
        self.assertIsNone(resolve("claude", "claude-opus-5-5", self.catalog))

    def test_canonical_id_matches_across_providers(self):
        with open(self.catalog, "w", encoding="utf-8") as fh:
            json.dump(
                {
                    "gateway": {
                        "models": {
                            "claude-opus-5-5": {
                                "canonical_model_id": "anthropic/claude-opus-5-5",
                                "limit": {"context": 1000000},
                            }
                        }
                    }
                },
                fh,
            )
        self.assertEqual(resolve("anthropic", "claude-opus-5-5", self.catalog), 1000000)

    def test_unknown_model_is_none(self):
        self.assertIsNone(resolve("deepseek", "not-a-model", self.catalog))

    def test_missing_catalog_is_none(self):
        missing = os.path.join(self._dir.name, "absent.json")
        self.assertIsNone(resolve("deepseek", "deepseek-flash", missing))

    def test_corrupt_catalog_is_none(self):
        with open(self.catalog, "w", encoding="utf-8") as fh:
            fh.write("{not json")
        self.assertIsNone(resolve("deepseek", "deepseek-flash", self.catalog))

    def test_limit_without_a_context_key_is_none(self):
        with open(self.catalog, "w", encoding="utf-8") as fh:
            json.dump({"p": {"models": {"m": {"limit": {"output": 10}}}}}, fh)
        self.assertIsNone(resolve("p", "m", self.catalog))

    def test_catalog_is_found_under_xdg_cache_home(self):
        cache = os.path.join(self._dir.name, "cache")
        os.makedirs(os.path.join(cache, "opencode"))
        with open(os.path.join(cache, "opencode", "models.json"), "w", encoding="utf-8") as fh:
            json.dump(CATALOG, fh)

        with mock.patch.dict(
            os.environ, {"XDG_CACHE_HOME": cache}, clear=False
        ):
            os.environ.pop("OPENCODE_MODELS_JSON", None)
            self.assertEqual(resolve("deepseek", "deepseek-flash"), 1048576)


class CostRatesTest(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.catalog = os.path.join(self._dir.name, "models.json")

    def tearDown(self):
        self._dir.cleanup()

    def _write(self, catalog):
        with open(self.catalog, "w", encoding="utf-8") as fh:
            json.dump(catalog, fh)

    def test_returns_the_published_per_million_rates(self):
        self._write(
            {
                "cortecs": {
                    "models": {
                        "kimi-k3": {
                            "id": "kimi-k3",
                            "cost": {"input": 3, "output": 14.999},
                        }
                    }
                }
            }
        )

        self.assertEqual(
            cost_rates("cortecs", "kimi-k3", self.catalog),
            {"input": 3.0, "output": 14.999},
        )

    def test_a_published_zero_rate_is_kept(self):
        # 260 catalog models publish a zero beside a paid rate (free cache
        # reads, free output on embeddings); dropping it charges those tokens
        # at the other rate.
        self._write(
            {"p": {"models": {"m": {"id": "m", "cost": {"input": 3, "cache_read": 0}}}}}
        )

        self.assertEqual(cost_rates("p", "m", self.catalog), {"input": 3.0, "cache_read": 0.0})

    def test_a_model_without_prices_has_no_rates(self):
        # A free or subscription-backed model is priced at nothing, which is not
        # the same answer as "the catalogue does not know this model".
        self._write({"opencode": {"models": {"free": {"id": "free"}}}})

        self.assertIsNone(cost_rates("opencode", "free", self.catalog))

    def test_unknown_model_is_none(self):
        self._write(CATALOG)

        self.assertIsNone(cost_rates("deepseek", "not-a-model", self.catalog))

    def test_non_numeric_prices_are_dropped(self):
        self._write(
            {"p": {"models": {"m": {"id": "m", "cost": {"input": "3", "output": 2}}}}}
        )

        self.assertEqual(cost_rates("p", "m", self.catalog), {"output": 2.0})


if __name__ == "__main__":
    unittest.main()
