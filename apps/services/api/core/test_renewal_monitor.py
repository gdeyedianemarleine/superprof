from io import StringIO
from unittest.mock import patch

from django.core.cache import cache
from django.core.management import call_command, CommandError
from django.test import TestCase, override_settings

from .monitoring import RENEWAL_RUN
from .tasks import renew_subscriptions


@override_settings(
    CACHES={
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "renewal-monitor-test",
        }
    }
)
class RenewalMonitorTests(TestCase):
    def setUp(self):
        cache.delete(RENEWAL_RUN)
        self.output = StringIO()

    def check(self, *args):
        call_command("check_renewals", *args, stdout=self.output)

    def test_manual_run_does_not_mask_stopped_scheduler(self):
        with self.assertRaisesMessage(CommandError, "12 minutes"):
            self.check()
        self.check("--apply")
        self.assertIsNone(cache.get(RENEWAL_RUN))
        renew_subscriptions()
        with patch("core.renewal.process_owner") as process:
            self.check()
            process.assert_not_called()
        self.assertIn('"failed": 0', self.output.getvalue())

    def test_failed_cycle_is_reported_until_recovery(self):
        with patch("core.renewal.process_due", return_value={"failed": 1}):
            with self.assertRaises(RuntimeError):
                renew_subscriptions()
            with self.assertRaises(CommandError):
                self.check("--apply")
        with self.assertRaises(CommandError):
            self.check()
        renew_subscriptions()
        self.check()
