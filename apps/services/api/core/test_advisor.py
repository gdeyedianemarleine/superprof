import os
from unittest.mock import patch

from django.test import TransactionTestCase
from . import advisor, tests, test_settlements
from .advisor_models import AdvisorPolicy, AdvisorUsage
from .models import Session, Event


class AdvisorTests(TransactionTestCase):
    reserve = tests.Pilot.reserve
    request = dict(task="budget", answers={"budget": "10 000 F CFA", "frequency": "1"})
    toggle = dict(role="parent", version=0, enabled=True)

    def setUp(self):
        test_settlements.SettlementFlows.setUp(self)
        test_settlements.SettlementFlows.enable_admin(self)
        Session.objects.filter(role="teacher").update(sms_verified=True)
        self.enterContext(
            patch.dict(
                os.environ,
                MINPROF_OLLAMA_ENABLED="true",
                MINPROF_OLLAMA_URL="https://ollama.example.org",
                MINPROF_OLLAMA_MODEL="local:3b",
                MINPROF_OLLAMA_TOKEN="test-only-token-with-no-credentials",
            )
        )
        self.tls = self.enterContext(patch("core.advisor._transport"))
        self.tls.return_value = dict(
            response="À vérifier", done=True, prompt_eval_count=20, eval_count=10
        )

    def test_default_and_permissions(self):
        for client, role in (
            (self.teacher, "teacher"),
            (self.admin, "admin"),
            (self.p, "parent"),
        ):
            profile = tests.api(client, advisor.MINE)
            self.assertFalse(profile["enabled"])
            self.assertEqual(profile["role"], role)
            self.assertEqual(
                {t["key"] for t in profile["tasks"]}, set(advisor.TASKS[role])
            )
            for task in profile["tasks"]:
                self.assertTrue(
                    set(task["fields"]) <= {f["key"] for f in profile["fields"]}
                )
        tests.api(self.p, advisor.MINE, self.request, 409)
        tests.api(self.teacher, advisor.ADMIN, status=403)
        tests.api(self.p, advisor.ADMIN, self.toggle, 403)
        tests.api(self.other, advisor.MINE, status=403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        tests.api(self.admin, advisor.ADMIN, status=403)
        tests.api(self.admin, advisor.MINE, status=403)
        self.tls.assert_not_called()

    def test_safe_config_and_roles(self):
        for invalid in [
            {"MINPROF_OLLAMA_ENABLED": "false"},
            {"MINPROF_OLLAMA_TOKEN": ""},
            {"MINPROF_OLLAMA_MODEL": "other:cloud"},
            {"MINPROF_OLLAMA_URL": "http://test.org"},
            {"MINPROF_OLLAMA_URL": "https://user@invalid.org/path"},
        ]:
            with patch.dict(os.environ, invalid):
                self.assertFalse(tests.api(self.admin, advisor.ADMIN)["configured"])
                tests.api(self.admin, advisor.ADMIN, self.toggle, 409)
        tests.api(self.admin, advisor.ADMIN, self.toggle)
        tests.api(self.admin, advisor.ADMIN, self.toggle, 409)
        self.assertTrue(tests.api(self.p, advisor.MINE)["enabled"])
        self.assertFalse(tests.api(self.teacher, advisor.MINE)["enabled"])
        with patch.dict(os.environ, MINPROF_OLLAMA_ENABLED="false"):
            tests.api(self.p, advisor.MINE, self.request, 409)
            tests.api(
                self.admin, advisor.ADMIN, dict(role="parent", enabled=False, version=1)
            )
        self.assertFalse(tests.api(self.p, advisor.MINE)["enabled"])
        self.tls.assert_not_called()

    def test_allowlist_and_usage(self):
        tests.api(self.admin, advisor.ADMIN, self.toggle)
        for payload in [
            self.request | {"name": self.owner.name},
            self.request | {"task": "lesson"},
            self.request | {"answers": {"frequency": self.owner.phone}},
            self.request
            | {"answers": {"budget": "10 000 F CFA", "frequency": self.owner.name}},
        ]:
            tests.api(self.p, advisor.MINE, payload, 422)
        self.tls.assert_not_called()
        result = tests.api(self.p, advisor.MINE, self.request)
        self.assertEqual(result, dict(draft="À vérifier"))
        body = self.tls.call_args.args[2]
        for secret in (self.owner.phone, self.owner.name, str(self.owner.pk)):
            self.assertNotIn(secret, str(body))
        self.assertFalse(body["stream"])
        self.assertIn("10 000 F CFA", body["prompt"])
        roles = tests.api(self.admin, advisor.ADMIN)["roles"]
        parent = next(row for row in roles if row["role"] == "parent")
        self.assertEqual(
            (parent["calls"], parent["tokens"], parent["failures"]), (1, 30, 0)
        )
        self.assertFalse(Event.objects.filter(action__contains="À vérifier").exists())
        self.assertFalse(AdvisorUsage.objects.filter(calls=0).exists())

    def test_provider_failure_is_private_and_metered(self):
        tests.api(self.admin, advisor.ADMIN, self.toggle)
        self.tls.side_effect = [
            TimeoutError("detail-prive"),
            dict(done=False),
            dict(
                done=True,
                response="https://test.org",
                prompt_eval_count=2,
                eval_count=20,
            ),
            dict(done=True, response="A" * 2401, prompt_eval_count=2, eval_count=20),
        ]
        for _ in range(4):
            result = tests.api(self.p, advisor.MINE, self.request, 422)
            self.assertEqual(set(result), {"error"})
            self.assertNotIn("detail-prive", str(result))
        row = AdvisorUsage.objects.get()
        self.assertEqual((row.calls, row.failures, row.tokens), (4, 4, 0))
        tests.api(self.p, advisor.MINE, self.request, 429)
        self.assertEqual(self.tls.call_count, 4)

    def test_deactivation_while_generating(self):
        tests.api(self.admin, advisor.ADMIN, self.toggle)

        def revoke(*args):
            AdvisorPolicy.objects.update(enabled=False)
            return dict(
                response="ne pas exposer",
                done=True,
                prompt_eval_count=20,
                eval_count=10,
            )

        self.tls.side_effect = revoke
        result = tests.api(self.p, advisor.MINE, self.request, 422)
        self.assertNotIn("ne pas exposer", str(result))
