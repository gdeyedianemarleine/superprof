from .coverage_models import SearchCoverage
from uuid import uuid4
from django.contrib.gis.db import models as m
from django.contrib.postgres.fields import DateTimeRangeField
from django.contrib.postgres.constraints import ExclusionConstraint


class Entity(m.Model):
    id = m.UUIDField(primary_key=True, default=uuid4)
    created = m.DateTimeField(auto_now_add=True)
    version = m.IntegerField(default=1)

    class Meta:
        abstract = True


def ref(cls, **kw):
    return m.ForeignKey(cls, on_delete=m.CASCADE, **kw)


def txt():
    return m.TextField(default="")


class Account(Entity):
    phone = m.TextField(unique=True)
    roles = m.JSONField(default=list)
    name = txt()
    active = m.BooleanField(default=True)
    approved = m.BooleanField(default=False)
    bio = txt()
    language = txt()
    reviewer = ref("self", null=True)
    reason = txt()
    calendar = m.JSONField(default=dict)
    calendar_version = m.PositiveIntegerField(default=1)
    fixture = m.BooleanField(default=False)


class Session(Entity):
    sms_verified = m.BooleanField(default=False)
    owner = ref(Account)
    digest = m.TextField(unique=True)
    role = txt()
    expires = m.DateTimeField()


class Consent(Entity):
    owner = ref(Account)
    purpose = txt()
    granted = m.BooleanField()


class Document(Entity):
    owner = ref(Account)
    kind = txt()
    data = m.BinaryField()


class Child(Entity):
    owner = ref(Account)
    nickname = txt()
    grade = txt()
    goal = txt()


class Home(Entity):
    owner = ref(Account)
    label = txt()
    area = txt()
    point = m.PointField(geography=True)
    instructions = txt()
    confirmed = m.BooleanField()
    archived = m.BooleanField(default=False)


class Subject(Entity):
    title = m.TextField(unique=True)
    active = m.BooleanField(default=True)


class Offer(Entity):
    tutor = ref(Account)
    subject = ref(Subject)
    area = txt()
    grade = txt()
    hourly = m.PositiveIntegerField()
    travel = m.PositiveIntegerField()
    radius = m.PositiveIntegerField()
    durations = m.JSONField()
    active = m.BooleanField(default=True)

    class Meta:
        constraints = [
            m.UniqueConstraint(
                fields=["tutor", "subject", "grade", "area"],
                condition=m.Q(active=True),
                name="unique_offer",
            )
        ]


class Presence(Entity):
    tutor = m.OneToOneField(Account, on_delete=m.CASCADE)
    session = ref(Session)
    point = m.PointField(geography=True, null=True)
    accuracy = m.FloatField(default=0)
    measured = m.DateTimeField(null=True)
    seq = m.IntegerField(default=0)
    expires = m.DateTimeField(db_index=True)
    end = m.DateTimeField()


class Search(Entity):
    session = ref(Session)
    home = ref(Home)
    filters = m.JSONField()
    expires = m.DateTimeField()


class Quote(Entity):
    learner = m.ForeignKey(Child, on_delete=m.PROTECT, null=True)
    objective = m.CharField(max_length=160, default="")
    parent = ref(Account)
    home = ref(Home)
    offer = ref(Offer)
    origin = m.UUIDField()
    filters = m.JSONField()
    price = m.JSONField()
    start = m.DateTimeField()
    expires = m.DateTimeField()


class Booking(Entity):
    reschedule = m.JSONField(default=dict)
    online_request = m.CharField(max_length=12, default="")
    quote = m.OneToOneField(Quote, on_delete=m.PROTECT)
    tutor = ref(Account)
    child = ref(Child)
    state = m.TextField(default="En attente")
    start = m.DateTimeField()
    deadline = m.DateTimeField()
    meeting = txt()
    pin = txt()
    pin_end = m.DateTimeField(null=True)
    attempts = m.IntegerField(default=0)
    report = m.JSONField(default=dict)
    assessment = m.JSONField(default=dict)
    observation = m.CharField(max_length=16, default="")
    exercise = m.CharField(max_length=400, default="")
    correction = m.CharField(max_length=400, default="")
    followup_at = m.DateTimeField(null=True)
    followup_reminder = m.BooleanField(default=False)
    followup_result = m.CharField(max_length=16, default="")
    followup_recorded = m.DateTimeField(null=True)
    payment = txt()
    cancel_reason = txt()
    cancelled_by = txt()
    rating = m.PositiveSmallIntegerField(null=True)
    review = txt()
    closed = m.DateTimeField(null=True)


class Allocation(Entity):
    booking = m.OneToOneField(Booking, on_delete=m.CASCADE)
    child = ref(Child)
    tutor = ref(Account)
    lesson = DateTimeRangeField()
    reserved = DateTimeRangeField(null=True)

    class Meta:
        constraints = [
            ExclusionConstraint(
                name="no_overlap_" + who, expressions=[(who, "="), (period, "&&")]
            )
            for who, period in [("tutor", "reserved"), ("child", "lesson")]
        ]


class Message(Entity):
    booking = ref(Booking)
    sender = ref(Account)
    text = txt()
    read = m.DateTimeField(null=True)
    hidden = m.BooleanField(default=False)


class Block(Entity):
    owner = ref(Account, related_name="+")
    target = ref(Account)


class Ticket(Entity):
    booking = ref(Booking)
    author = ref(Account, related_name="+")
    agent = ref(Account, null=True)
    reason = txt()
    state = m.TextField(default="Ouvert")
    decision = txt()
    kind = txt()
    reply = txt()
    replied_at = m.DateTimeField(null=True)

    class Meta:
        constraints = [
            m.UniqueConstraint(
                fields=["booking"],
                condition=m.Q(kind="absence"),
                name="one_absence_per_booking",
            )
        ]


class Event(Entity):
    actor = ref(Account, related_name="+", null=True)
    recipient = ref(Account, null=True)
    action = txt()
    resource = m.UUIDField()
    delivered = m.DateTimeField(null=True)


class Receipt(Entity):
    owner = ref(Account)
    key = txt()
    digest = txt()
    result = m.JSONField()

    class Meta:
        unique_together = [("owner", "key")]


class Reminder(Entity):
    booking = ref(Booking)
    recipient = ref(Account)
    due = m.DateTimeField(db_index=True)
    label = txt()


class PrivacyRequest(Entity):
    owner = ref(Account, related_name="privacy_requests")
    kind = m.CharField(max_length=12)
    state = m.CharField(max_length=30, default="Reçue")
    agent = ref(Account, null=True, related_name="privacy_cases")
    decision = txt()

    class Meta:
        constraints = [
            m.UniqueConstraint(
                fields=["owner", "kind"],
                condition=m.Q(state__in=["Reçue", "En cours"]),
                name="one_open_privacy_request",
            )
        ]


class ReviewModeration(Entity):
    booking = m.OneToOneField(Booking, related_name="moderation", on_delete=m.PROTECT)
    agent = m.ForeignKey(
        Account, null=True, related_name="review_cases", on_delete=m.PROTECT
    )
    state = m.CharField(max_length=32, default="Signalé")
    reason = txt()
    decision = txt()
    appeal = txt()
    final_decision = txt()


class MessageModeration(Entity):
    message = m.OneToOneField(Message, related_name="moderation", on_delete=m.CASCADE)
    agent = m.ForeignKey(
        Account, null=True, related_name="message_cases", on_delete=m.PROTECT
    )
    state = m.CharField(max_length=32, default="Signalé")
    reason = txt()
    decision = txt()
    appeal = txt()
    final_decision = txt()


class ApplicationDraft(Entity):
    owner = m.OneToOneField(Account, on_delete=m.CASCADE)
    payload = txt()


class VerifiedEmail(Entity):
    owner = m.OneToOneField(Account, related_name="verified_email", on_delete=m.CASCADE)
    address = m.TextField()  # chiffré via common.seal
    verified_at = m.DateTimeField()


class Checkout(Entity):
    booking = m.OneToOneField(Booking, on_delete=m.PROTECT)
    amount = m.PositiveIntegerField()
    method = m.CharField(max_length=20)
    state = m.CharField(max_length=16, default="queued")
    request_id = m.UUIDField(null=True, unique=True)
    redirect = txt()
    next_check = m.DateTimeField()


class Favorite(Entity):
    owner = ref(Account, related_name="favorites")
    tutor = ref(Account, related_name="+")

    class Meta:
        constraints = [
            m.UniqueConstraint(fields=["owner", "tutor"], name="unique_favorite_tutor"),
            m.CheckConstraint(
                condition=~m.Q(owner=m.F("tutor")), name="no_self_favorite"
            ),
        ]


from .material_models import Material


from .waitlist_models import WaitEntry
from .settlement_models import Refund, Settlement
from .package_models import LessonPackage, PackageUse


class ServiceZone(Entity):
    fixture = m.BooleanField()
    place = m.BigIntegerField()
    label = m.CharField(max_length=100)
    locality = m.CharField(max_length=100)
    key = m.TextField()
    lat = m.FloatField()
    lon = m.FloatField()
    active = m.BooleanField(default=True)

    class Meta:
        constraints = [
            m.UniqueConstraint(fields=["fixture", "key"], name="service_zone_key")
        ]


from .school_models import SchoolRecord
from .cms_models import CmsEntry, CmsRevision, ContactRequest
from .learner_models import LearnerDetails, GradeChange
from .recruitment_models import (
    CareerPost,
    CareerApplication,
    CareerFavorite,
    CareerSubscription,
)
from .budget_models import FamilyBudget
from .library_models import TeachingResource
from .campaign_models import Campaign, CampaignPreference, CampaignRead
from .plan_models import Plan, PlanRevision, Enrollment, PlanPayment
from .permission_models import StaffRestrictions
from .guardian_models import GuardianGrant
from .professional_models import ProfessionalProfile
from .homework_models import HomeworkRevision
from .price_models import PriceRevision
from .renewal_models import RenewalPolicy
from .refund_models import PlanRefund
from .allowance_models import AllowanceUse
from .fne_models import FiscalLink
from .withdrawal_models import Withdrawal
from .reply_models import ReviewReply
from .tutor_link_models import TutorLink
from .home_location_models import HomeFavorite
from .budget_target_models import BudgetTarget
from .template_models import ReportTemplate, TemplateRevision
from .advisor_models import AdvisorPolicy, AdvisorUsage
from .invite_models import TutorInvite
from .goal_models import TeacherGoal
from .study_models import StudyGoal
from .cost_models import CostEntry, CostProjection
from .curriculum_models import CurriculumEntry, CurriculumRevision
from .incident_models import SafetyIncident
from .extension_models import LessonExtension


class InboxDelivery(m.Model):
    """File transactionnelle pour le signal de rafraîchissement privé."""

    event = m.OneToOneField(Event, primary_key=True, on_delete=m.CASCADE)
    due = m.DateTimeField(null=True, db_index=True)
    attempts = m.PositiveSmallIntegerField(default=0)
