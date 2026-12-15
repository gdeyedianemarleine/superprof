"""Retraits en XOF. Tests sans appel au prestataire."""

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

from django.db import connections
from django.test import TransactionTestCase
from . import tests, test_payouts
from .common import Failure
from .models import Session, Settlement, Ticket
from .payouts import confirm
from .withdrawals import MINE, ADMIN
from .withdrawal_models import Withdrawal

api = tests.api


class TeacherWithdrawals(TransactionTestCase):
    reserve = tests.Pilot.reserve
    signed = test_payouts.TeacherPayoutTests.signed

    def setUp(self):
        test_payouts.TeacherPayoutTests.setUp(self)
        Session.objects.filter(owner=self.b.tutor).update(sms_verified=True)
        self.data = dict(booking=str(self.b.pk), version=self.c.version, amount=4325)
        self.approve = dict(version=1, approve=True, reason="")

    def request(self):
        row = api(self.teacher, MINE, self.data)
        self.cancel = f"{MINE}/{row['id']}/cancel"
        self.decide = f"{ADMIN}/{row['id']}/decision"
        return row

    def test_confirmed_only_with_proof_after_approval(self):
        row = api(self.teacher, MINE)["items"][0]
        self.assertEqual(row["amount"], 4325)
        self.assertEqual(row["commission"], 675)
        self.assertNotIn(str(self.c.request_id), str(row))
        pending = self.request()
        api(self.teacher, MINE, self.data, 409)
        self.assertEqual(api(self.teacher, MINE)["total"], 0)
        self.assertEqual(api(self.admin, ADMIN)["items"][0]["id"], pending["id"])
        self.assertFalse(api(self.admin, "admin/payouts")["items"][0]["request"])
        outdated = self.signed()
        with self.assertRaises(Failure):
            confirm(outdated)
        api(self.admin, self.decide, self.approve)
        api(self.teacher, self.cancel, dict(version=2), 409)
        with self.assertRaises(Failure):
            confirm(outdated)
        self.assertEqual(api(self.teacher, MINE + "?state=approved")["total"], 1)
        self.assertTrue(api(self.admin, "admin/payouts")["items"][0]["request"])
        proof = self.signed()
        confirm(proof, dry_run=True)
        self.assertEqual(Withdrawal.objects.get().state, "approved")
        self.assertFalse(Settlement.objects.exists())
        confirm(proof)
        confirm(proof)
        self.assertEqual(Withdrawal.objects.get().settlement, Settlement.objects.get())
        row = api(self.teacher, MINE + "?state=confirmed")["items"][0]
        self.assertTrue(row["confirmed"])
        self.assertEqual(row["id"], pending["id"])

    def test_external_payment_preceding_request(self):
        earlier = self.signed()
        self.request()
        confirm(earlier)
        self.assertEqual(api(self.teacher, MINE + "?state=cancelled")["total"], 1)
        self.assertEqual(api(self.teacher, MINE)["total"], 0)
        self.assertEqual(Settlement.objects.count(), 1)

    def test_refusal_cancel_and_resubmit(self):
        self.request()
        api(self.teacher, self.cancel, dict(version=1))
        api(self.admin, self.decide, self.approve, 409)
        api(self.teacher, MINE, self.data, 409)
        self.data["version"] = api(self.teacher, MINE)["items"][0]["version"]
        self.request()
        refuse = self.approve | dict(approve=False)
        api(self.admin, self.decide, refuse, 422)
        reason = "Le rapprochement est incomplet."
        api(self.admin, self.decide, refuse | dict(reason=reason))
        self.assertNotIn(reason, Withdrawal.objects.get(state="declined").decision)
        self.assertEqual(
            api(self.teacher, MINE + "?state=declined")["items"][0]["reason"], reason
        )
        with self.assertRaises(Failure):
            confirm(self.signed())

    def test_authorization_and_totals(self):
        api(self.p, MINE, status=403)
        api(self.teacher, ADMIN, status=403)
        api(self.teacher, MINE + "?state=pending&state=confirmed", status=422)
        api(self.teacher, MINE, self.data | dict(amount=4326), 409)
        api(self.teacher, MINE, self.data | dict(version=True), 422)
        self.request()
        api(self.teacher, self.decide, self.approve, 403)
        self.admin.defaults["HTTP_X_MOBILE"] = "1"
        api(self.admin, ADMIN, status=403)
        Session.objects.filter(owner=self.b.tutor).update(sms_verified=False)
        api(self.teacher, MINE, status=403)

    def test_new_dispute_prevents_approval(self):
        self.request()
        Ticket.objects.create(booking=self.b, author=self.owner, reason="Litige")
        api(self.admin, self.decide, self.approve, 409)
        self.assertEqual(api(self.admin, ADMIN)["items"][0]["block"], "Litige ouvert")
        self.assertFalse(Settlement.objects.exists())

    def test_support_closure_keeps_approved_withdrawal_blocked(self):
        from .resolution import CLOSED_BY_SUPPORT

        self.request()
        api(self.admin, self.decide, self.approve)
        ticket = Ticket.objects.create(
            booking=self.b, author=self.owner, reason="Signalement"
        )
        self.b.state = "En revue"
        self.b.save(update_fields=["state"])
        path = "?state=approved"
        self.assertEqual(
            api(self.teacher, MINE + path)["items"][0]["block"], "Litige ouvert"
        )
        ticket.state = "Clôturé"
        ticket.save(update_fields=["state"])
        self.b.state = CLOSED_BY_SUPPORT
        self.b.save(update_fields=["state"])
        for client, route in ((self.teacher, MINE), (self.admin, ADMIN)):
            row = api(client, route + path)["items"][0]
            self.assertEqual(row["block"], "Rapprochement manuel")
        self.assertEqual(api(self.admin, "admin/payouts")["total"], 0)
        with self.assertRaises(Failure):
            confirm(self.signed())
        self.assertFalse(Settlement.objects.exists())

    def test_concurrent_creation(self):
        gate = Barrier(2, timeout=15)

        def run(_):
            try:
                gate.wait()
                return self.teacher.post(
                    "/api/v1/" + MINE,
                    self.data,
                    content_type="application/json",
                    HTTP_X_MINPROF="1",
                ).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(run, range(2))), [200, 409])
        self.assertEqual(Withdrawal.objects.count(), 1)

    def test_refund_closes_approved_withdrawal_only_after_proof(self):
        from .test_settlements import SettlementFlows
        from .models import Refund, Event

        self.request()
        api(self.admin, self.decide, self.approve)
        self.c.refresh_from_db()
        api(self.p, self.path, self.payload | dict(version=self.c.version))
        self.assertEqual(Withdrawal.objects.get().state, "approved")
        self.assertFalse(api(self.admin, "admin/payouts")["items"][0]["request"])
        refund = Refund.objects.get()
        for _ in range(2):
            SettlementFlows.post(
                self,
                refund_id=refund.pk,
                beneficiary=self.owner.pk,
                amount=refund.amount,
                commission=0,
            )
        self.assertEqual(Withdrawal.objects.get().state, "cancelled")
        self.assertEqual(
            Event.objects.filter(action="Retrait clôturé après remboursement").count(),
            1,
        )
        self.assertEqual(api(self.admin, ADMIN + "?state=approved")["total"], 0)
        self.assertTrue(
            api(self.teacher, MINE + "?state=cancelled")["items"][0]["reason"]
        )
        with self.assertRaises(Failure):
            confirm(self.signed())

    def test_changed_terms_hide_references_after_approval(self):
        self.request()
        api(self.admin, self.decide, self.approve)
        quote = self.b.quote
        quote.price["commissionBps"] = 1505
        quote.save()
        item = api(self.admin, "admin/payouts")["items"][0]
        self.assertFalse(item["request"])
        self.assertFalse(item["beneficiary"])
        self.assertIsNone(item["net"])
        self.assertEqual(
            api(self.admin, ADMIN + "?state=approved")["items"][0]["block"],
            item["status"],
        )
        with self.assertRaises(Failure):
            confirm(self.signed(commission=677, amount=4323))
