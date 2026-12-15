from unittest.mock import patch
from django.db import transaction
from django.test import TransactionTestCase
from .common import audit, now, dispatch_inbox
from .models import Account, Event, InboxDelivery
from .tasks import retry_inbox


class DeliveryTests(TransactionTestCase):
    def setUp(self):
        self.owner = Account.objects.create(phone="+2250100000000", roles=["parent"])
        self.send = self.enterContext(patch("core.common.notify_inbox"))

    def test_after_commit_only(self):
        with transaction.atomic():
            audit(None, "Échéance", self.owner, self.owner)
            self.send.assert_not_called()
            transaction.set_rollback(True)
        self.assertFalse(InboxDelivery.objects.exists())
        self.assertFalse(Event.objects.exists())
        self.send.assert_not_called()
        audit(None, "Contrôle interne", self.owner)
        retry_inbox()
        self.send.assert_not_called()

    def test_recovery_with_single_event(self):
        self.send.side_effect = OSError()
        audit(None, "Échéance", self.owner, self.owner)
        item = InboxDelivery.objects.get()
        self.assertEqual(item.attempts, 1)
        retry_inbox()
        self.send.assert_called_once_with(self.owner.pk)
        self.send.side_effect = None
        InboxDelivery.objects.update(due=now())
        retry_inbox()
        dispatch_inbox(item.event_id)
        self.assertEqual(self.send.call_count, 2)
        self.assertFalse(InboxDelivery.objects.exists())
        self.assertIsNotNone(Event.objects.get().delivered)

    def test_exhaustion_preserves_inbox_and_stops(self):
        self.send.side_effect = OSError()
        audit(None, "Échéance", self.owner, self.owner)
        for i in range(4):
            InboxDelivery.objects.update(due=now())
            retry_inbox()
        retry_inbox()
        self.assertIsNone(InboxDelivery.objects.get().due)
        self.assertEqual(self.send.call_count, 5)
        self.assertIsNone(Event.objects.get().delivered)
