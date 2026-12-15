"""Contrat OpenAPI des devis et du cycle de vie des séances."""

from .pedagogy import LEVELS

TEXT = {"type": "string"}
UUID = dict(TEXT, format="uuid")
STAMP = dict(TEXT, format="date-time")
BOOL = {"type": "boolean"}
VERSION = {"type": "integer", "minimum": 1}
CODE = dict(TEXT, pattern="^[0-9]{6}$")
KIND = dict(TEXT, enum=["export", "fermeture"])
LEVEL = dict(TEXT, enum=list(LEVELS))
OPTIONAL_LEVEL = dict(TEXT, enum=["", *LEVELS])
REPORT = {
    name: dict(TEXT, minLength=1, maxLength=800)
    for name in ("acquis", "difficultés", "devoirs", "suite", "durée")
}


def ref(name):
    return {"$ref": "#/components/schemas/" + name}


def obj(fields, optional=()):
    required = [k for k in fields if k not in optional]
    return {
        "type": "object",
        "properties": fields,
        **({"required": required} if required else {}),
    }


def many(item):
    return {"type": "array", "items": item}


def content(value):
    return {"application/json": {"schema": value}}


def action(name, optional=(), **fields):
    return obj(
        dict(action=dict(TEXT, enum=[name]), version=VERSION, **fields), optional
    )


def action_schema():
    exercise = dict(TEXT, minLength=1, maxLength=400)
    report = action("report", **REPORT)
    report["description"] = (
        "Le bilan seul reste accepté. Pour proposer le défi, renseigner ensemble observation, exercise et correction."
    )
    report["oneOf"] = [
        {
            "not": {
                "anyOf": [
                    {"required": [k]} for k in ("observation", "exercise", "correction")
                ]
            }
        },
        obj(dict(observation=LEVEL, exercise=exercise, correction=exercise)),
    ]
    return {
        "oneOf": [
            *(action(name) for name in ("depart", "arrive", "pin", "paid", "received")),
            action("accept", arrivalConfirmed=dict(BOOL, enum=[True])),
            action("counter", start=STAMP),
            action("online_request"),
            action("online_withdraw"),
            action("online_reply", interested=BOOL),
            action(
                "refuse", reason=dict(TEXT, enum=["Indisponible", "Trajet impossible"])
            ),
            action("cancel", reason=dict(TEXT, minLength=1, maxLength=100)),
            action("start", code=CODE),
            action("delay", minutes={"type": "integer", "minimum": 1, "maximum": 120}),
            report,
            action(
                "finish",
                optional=("reminder",),
                reminder=dict(
                    BOOL,
                    default=False,
                    description="Rappel interne facultatif, uniquement si un exercice existe.",
                ),
            ),
            action(
                "followup",
                result=dict(
                    LEVEL,
                    description="Retour du parent une seule fois à partir de J+7 après validation du bilan.",
                ),
            ),
            action(
                "review",
                rating={"type": "integer", "minimum": 1, "maximum": 5},
                text=exercise,
            ),
            action("message", text=dict(TEXT, minLength=1, maxLength=1500)),
            *(
                action(name, reason=dict(TEXT, minLength=1, maxLength=500))
                for name in ("dispute", "absence", "absence_reply")
            ),
            action(
                "block",
                optional=("message_id",),
                reason=dict(TEXT, minLength=1, maxLength=500),
                message_id=UUID,
            ),
        ]
    }


REVIEW_CASE = obj(dict(id=UUID, state=TEXT, version=VERSION, decision=TEXT))
REVIEW_TEXT = dict(TEXT, minLength=1, maxLength=500)
OBSERVATION = dict(year={"type": "integer"}, value={"type": "number"})
SERIES = obj(
    dict(
        **OBSERVATION,
        code=TEXT,
        label=TEXT,
        unit=TEXT,
        url=TEXT,
        updated_at=dict(TEXT, format="date"),
        history=many(obj(OBSERVATION))
    )
)


REVISION = {"type": "integer", "minimum": 0}
DRAFT = dict(
    name=dict(TEXT, maxLength=40),
    bio=dict(TEXT, maxLength=500),
    language=dict(TEXT, maxLength=100),
)
NUMBER = {"type": "integer", "minimum": 0}
OFFER = dict(
    subject=TEXT,
    grade=TEXT,
    area=dict(TEXT, maxLength=100),
    hourly=VERSION,
    travel=NUMBER,
    durations=many({"type": "integer", "enum": [60, 90, 120]}),
)
RADIUS = {"type": "integer", "enum": [2000, 5000, 10000]}
PRICES = many(obj(dict(duration=VERSION, total=NUMBER)))


FINANCE_STATUSES = [
    "due",
    "declared",
    "confirmed",
    "jeko",
    "allowance",
    "disputed",
    "pending",
    "review",
]
ADMIN_ROLES = ["parent", "teacher", "support", "verifier"]
ACCOUNT_FIELDS = dict(version=VERSION, reason=dict(TEXT, minLength=10, maxLength=300))
COVERAGE_METRICS = dict(
    searches=NUMBER, empty=NUMBER, matched=NUMBER, coverage=dict(NUMBER, maximum=100)
)
ADMIN_FILTERS = {
    "admin/refunds": dict(
        page=VERSION, state=dict(TEXT, enum=["pending", "confirmed", "declined"])
    ),
    "admin/coverage": dict(
        start=dict(TEXT, format="date"),
        end=dict(TEXT, format="date"),
        area=TEXT,
        subject=TEXT,
    ),
    "admin/accounts": dict(
        page=VERSION,
        role=dict(TEXT, enum=ADMIN_ROLES),
        scope=dict(TEXT, enum=["staff", "dual", "approved", "applications"]),
        q=dict(TEXT, minLength=4, maxLength=36),
        status=dict(TEXT, enum=["active", "suspended"]),
    ),
    "admin/finance": dict(
        page=VERSION,
        start=dict(TEXT, format="date"),
        end=dict(TEXT, format="date"),
        status=dict(TEXT, enum=FINANCE_STATUSES),
    ),
}


SUBJECTS = dict(many(TEXT), minItems=1, maxItems=20, uniqueItems=True)
WAIT_ENTRY = obj(
    dict(
        id=UUID,
        subject=TEXT,
        subjects=SUBJECTS,
        publicName=dict(TEXT, minLength=1, maxLength=40),
        minRating=dict(VERSION, maximum=5),
        grade=TEXT,
        area=TEXT,
        language=TEXT,
        duration=VERSION,
        budget=NUMBER,
        radius=RADIUS,
        start=dict(STAMP, nullable=True),
        expires=STAMP,
    ),
    optional=("subjects", "publicName", "minRating"),
)
PERIOD = dict(start=dict(TEXT, format="date"), end=dict(TEXT, format="date"))
DIFFERENCE = obj(
    dict(
        reference=TEXT,
        issue=dict(
            TEXT,
            enum=[
                "duplicate",
                "missing_local",
                "missing_statement",
                "amount_mismatch",
                "missing_reference",
            ],
        ),
        expected=dict(NUMBER, nullable=True),
        received=dict(NUMBER, nullable=True),
        line=dict(VERSION, nullable=True),
    )
)
MOVE = dict(
    obj(
        dict(start=STAMP, author=dict(TEXT, enum=["parent", "teacher"]), can_reply=BOOL)
    ),
    nullable=True,
)
GRADE = obj(
    dict(
        date=STAMP,
        score={"type": "number", "minimum": 0, "maximum": 100},
        scale=dict(VERSION, enum=[10, 20, 100]),
        comment=dict(TEXT, minLength=1, maxLength=400),
        delta={"type": "number", "nullable": True},
    )
)


PACKAGE_FIELDS = dict(
    child=UUID,
    subject=TEXT,
    start=dict(TEXT, format="date"),
    end=dict(TEXT, format="date"),
    quota=dict(VERSION, maximum=100),
)
PACKAGE = obj(
    dict(
        **PACKAGE_FIELDS,
        id=UUID,
        nickname=TEXT,
        used=NUMBER,
        restored=NUMBER,
        remaining=NUMBER,
        status=dict(TEXT, enum=["upcoming", "active", "exhausted", "expired", "closed"])
    )
)
REFUND_FIELDS = dict(
    id=UUID,
    amount=VERSION,
    created=STAMP,
    state=dict(TEXT, enum=["pending", "declined", "confirmed"]),
    reason=TEXT,
    decision=TEXT,
)
REFUND_VIEW = obj(
    dict(
        version=VERSION,
        amount=VERSION,
        available=NUMBER,
        items=many(obj(REFUND_FIELDS)),
    )
)
MOTIVE = dict(TEXT, minLength=10, maxLength=300)
FILE_FORMAT = dict(TEXT, enum=["pdf", "jpg", "png"])
BINARY_FIELDS = dict(
    format=FILE_FORMAT, base64=dict(TEXT, format="byte", maxLength=1398104)
)


def schemas():
    booking = obj(
        dict(
            id=UUID,
            child=dict(
                UUID, nullable=True, description="Identifiant réservé au parent."
            ),
            learner_ref=dict(
                TEXT,
                nullable=True,
                pattern="^[a-f0-9]{64}$",
                description="Référence propre au répétiteur après accord.",
            ),
            blocked=BOOL,
            nickname=TEXT,
            grade=TEXT,
            tutor=TEXT,
            mode=dict(TEXT, enum=["home"]),
            can_contact=BOOL,
            can_repeat=BOOL,
            reschedule=MOVE,
            can_request_online=BOOL,
            can_reply_online=BOOL,
            online_request=dict(
                TEXT, enum=["", "requested", "withdrawn", "interested", "declined"]
            ),
            area=TEXT,
            subject=TEXT,
            price=ref("Price"),
            start=STAMP,
            deadline=STAMP,
            state=TEXT,
            version=VERSION,
            objective=dict(
                TEXT,
                maxLength=160,
                description="Masqué au répétiteur avant confirmation ou si le contact est bloqué.",
            ),
            observation=OPTIONAL_LEVEL,
            exercise=dict(TEXT, maxLength=400),
            correction=dict(TEXT, maxLength=400),
            followup_at=dict(STAMP, nullable=True),
            reminder=BOOL,
            result=OPTIONAL_LEVEL,
            report=obj(REPORT, optional=REPORT),
            payment=TEXT,
            settlement=dict(TEXT, nullable=True, enum=[*FINANCE_STATUSES, None]),
            checkout=TEXT,
            online_eligible=BOOL,
            cancel_reason=TEXT,
            cancelled_by=dict(TEXT, enum=["", "parent", "teacher"]),
            absence=dict(
                obj(
                    dict(
                        author=dict(TEXT, enum=["parent", "teacher"]),
                        reason=TEXT,
                        reply=TEXT,
                        can_reply=BOOL,
                        state=TEXT,
                        decision=TEXT,
                    )
                ),
                nullable=True,
            ),
            rating={"type": "integer", "nullable": True, "minimum": 1, "maximum": 5},
            review=TEXT,
            moderation=dict(REVIEW_CASE, nullable=True),
            tickets=many(obj(dict(id=UUID, state=TEXT, decision=TEXT))),
            history=many(obj(dict(action=TEXT, created=STAMP))),
        )
    )
    quote = obj(
        dict(search=UUID, offer=UUID, child=UUID, objective=dict(TEXT, maxLength=160)),
        optional=("child", "objective"),
    )
    quote["description"] = (
        "Un objectif non vide exige l’enfant du foyer. Ce choix lie le devis à cet enfant."
    )
    quote["anyOf"] = [
        {"required": ["child"]},
        {"properties": {"objective": {"enum": [""]}}},
    ]
    amounts = {
        k: {"type": "integer", "minimum": 0}
        for k in ("hourly", "course", "travel", "total", "fee", "discount")
    }
    coords = dict(
        lat={"type": "number", "minimum": -90, "maximum": 90},
        lon={"type": "number", "minimum": -180, "maximum": 180},
    )
    public = dict(name=TEXT, id={"type": "integer"}, kind=TEXT, region=TEXT, **coords)
    return {
        "GeoLocation": obj(public),
        "LocalPosition": dict(
            obj(dict(consent=dict(BOOL, enum=[True]), **coords)),
            additionalProperties=False,
        ),
        "NearestLocation": obj(
            dict(
                nearby_city=TEXT,
                boundary=dict(
                    TEXT,
                    description="Zone OSM indicative de niveau 8, vide si indéterminée.",
                ),
                boundary_uncertain=BOOL,
                boundary_id={
                    "type": "integer",
                    "minimum": 0,
                    "description": "Relation OSM ou zéro si inconnue.",
                },
                distance_m={"type": "integer", "minimum": 0, "maximum": 15000},
                **public
            )
        ),
        "ReviewReason": obj(dict(reason=REVIEW_TEXT, version=VERSION)),
        "ReviewDecision": obj(dict(decision=REVIEW_TEXT, hide=BOOL, version=VERSION)),
        "LearnerUpdate": obj(
            dict(
                nickname=dict(TEXT, minLength=1, maxLength=24),
                grade=dict(TEXT, minLength=1, maxLength=20),
                goal=dict(TEXT, maxLength=300),
                previous_grade=dict(TEXT, maxLength=20),
            ),
            optional=("previous_grade",),
        ),
        "SearchFilters": obj(
            dict(
                home=UUID,
                replacement=UUID,
                subject=TEXT,
                subjects=SUBJECTS,
                sort=dict(
                    TEXT,
                    enum=[
                        "subjects",
                        "near",
                        "price_asc",
                        "price_desc",
                        "rating",
                        "relevance",
                        "fresh",
                    ],
                ),
                minRating=dict(VERSION, maximum=5),
                publicName=dict(TEXT, minLength=1, maxLength=40),
                weights=dict(many(dict(NUMBER, maximum=100)), minItems=5, maxItems=5),
                grade=TEXT,
                duration={"type": "integer", "enum": [60, 90, 120]},
                radius=RADIUS,
                budget=NUMBER,
                language=TEXT,
                start=dict(STAMP, nullable=True),
            ),
            optional=(
                "replacement",
                "subject",
                "subjects",
                "language",
                "start",
                "sort",
                "minRating",
                "publicName",
                "weights",
            ),
        )
        | {"oneOf": [{"required": ["subject"]}, {"required": ["subjects"]}]},
        "SearchSnapshot": obj(
            dict(
                id=UUID,
                version=VERSION,
                time=STAMP,
                zones=many(obj(dict(id=TEXT, label=TEXT, count=VERSION))),
                items=many(
                    obj(
                        dict(
                            id=UUID,
                            zone=TEXT,
                            name=TEXT,
                            price=ref("Price"),
                            subject=TEXT,
                            grade=TEXT,
                            tutor=UUID,
                            rating={"type": "number", "nullable": True},
                            qualifications=obj(
                                dict(
                                    degreeListed=BOOL,
                                    years=dict(NUMBER, nullable=True, maximum=80),
                                )
                            ),
                            score={"type": "number", "minimum": 0, "maximum": 100},
                            matches=many(
                                obj(dict(id=UUID, subject=TEXT, price=ref("Price")))
                            ),
                        ),
                        optional=("matches", "rating", "score", "qualifications"),
                    )
                ),
            )
        ),
        "VerificationDecision": {
            "oneOf": [
                obj(
                    dict(
                        approve=dict(BOOL, enum=[False]),
                        version=VERSION,
                        reason=dict(TEXT, minLength=1, maxLength=400),
                    )
                ),
                obj(
                    dict(
                        approve=dict(BOOL, enum=[True]),
                        version=VERSION,
                        reason=dict(TEXT, minLength=1, maxLength=400),
                        checks=obj(
                            dict(
                                identity=UUID,
                                diploma=UUID,
                                profile=dict(BOOL, enum=[True]),
                            )
                        ),
                    )
                ),
            ]
        },
        "ApplicationDraft": obj(dict(**DRAFT, version=REVISION)),
        "ApplicationSubmission": obj(
            dict(**DRAFT, draft_version=REVISION), optional=("draft_version",)
        ),
        "OfferInput": obj(
            dict(**OFFER, radius=RADIUS, version=VERSION, active=BOOL),
            optional=("version", "active"),
        ),
        "CalendarChange": obj(
            dict(
                version=VERSION,
                calendar={
                    "type": "object",
                    "maxProperties": 373,
                    "description": "Jours 0 (lundi) à 6 (dimanche), ou dates AAAA-MM-JJ prioritaires. Une liste vide ferme la journée. Intervalles en minutes, heure d’Abidjan.",
                    "additionalProperties": dict(
                        many(
                            dict(
                                many(
                                    {"type": "integer", "minimum": 0, "maximum": 1440}
                                ),
                                minItems=2,
                                maxItems=2,
                            )
                        ),
                        maxItems=24,
                    ),
                },
            )
        ),
        "ConsentChoice": obj(
            dict(purpose=dict(TEXT, enum=["gps", "marketing"]), granted=BOOL)
        ),
        "ContactEmail": obj(
            dict(
                email=dict(TEXT, nullable=True),
                verified_at=dict(STAMP, nullable=True),
                available=BOOL,
                local=BOOL,
            )
        ),
        "EmailRequest": obj(dict(email=dict(TEXT, format="email", maxLength=254))),
        "EmailProof": obj(dict(id=UUID, code=CODE)),
        "AccountRow": obj(
            dict(
                id=UUID,
                version=VERSION,
                active=BOOL,
                approved=BOOL,
                roles=many(TEXT),
                fixture=BOOL,
                sessions=NUMBER,
            )
        ),
        "AccountAction": {
            "oneOf": [
                dict(
                    obj(
                        dict(
                            **ACCOUNT_FIELDS,
                            action=dict(TEXT, enum=["revoke_one"]),
                            session=dict(TEXT, pattern="^[0-9a-f]{64}$")
                        )
                    ),
                    additionalProperties=False,
                ),
                dict(
                    obj(
                        dict(
                            **ACCOUNT_FIELDS,
                            action=dict(TEXT, enum=["suspend", "reactivate", "revoke"])
                        )
                    ),
                    additionalProperties=False,
                ),
                dict(
                    obj(
                        dict(
                            **ACCOUNT_FIELDS,
                            action=dict(TEXT, enum=["grant", "remove"]),
                            role=dict(TEXT, enum=["support", "verifier"])
                        )
                    ),
                    additionalProperties=False,
                ),
            ]
        },
        "FavoriteInput": obj(dict(search=UUID, offer=UUID)),
        "ExportCode": obj(dict(code=CODE)),
        "FinanceOverview": obj(
            dict(
                start=dict(TEXT, format="date"),
                end=dict(TEXT, format="date"),
                currency=dict(TEXT, enum=["XOF"]),
                fixture=BOOL,
                alerts=many(
                    dict(
                        TEXT,
                        enum=[
                            "worker",
                            "stream",
                            "cache",
                            "bookings",
                            "reminders",
                            "expiry",
                        ],
                    )
                ),
                overview=obj(
                    {
                        field: NUMBER
                        for field in (
                            "parents",
                            "teachers",
                            "approved",
                            "requests",
                            "completed",
                            "cancelled",
                            "expired",
                            "open_tickets",
                            "unassigned",
                            "privacy",
                            "applications",
                            "moderation",
                        )
                    }
                ),
                totals=obj(
                    {
                        field: obj(dict(count=NUMBER, amount=NUMBER))
                        for field in FINANCE_STATUSES
                    }
                ),
                page=VERSION,
                pages=VERSION,
                count=NUMBER,
                items=many(
                    obj(
                        dict(
                            ref=TEXT,
                            date=dict(TEXT, format="date"),
                            amount=NUMBER,
                            status=dict(TEXT, enum=FINANCE_STATUSES),
                        )
                    )
                ),
            )
        ),
        "PhoneLogin": obj(
            dict(
                phone=TEXT,
                code=CODE,
                role=dict(
                    TEXT, enum=["parent", "teacher", "admin", "support", "verifier"]
                ),
            )
        ),
        "CheckoutRequest": dict(
            obj(
                dict(
                    version=VERSION,
                    method=dict(
                        TEXT, enum=["wave", "orange", "mtn", "moov", "djamo", "jeko"]
                    ),
                    confirm=dict(BOOL, enum=[True]),
                )
            ),
            additionalProperties=False,
        ),
        "Checkout": obj(dict(state=TEXT, amount=VERSION, method=TEXT, redirect=TEXT)),
        "PhoneTarget": obj(dict(phone=TEXT)),
        "PhoneProof": obj(dict(id=UUID, oldCode=CODE, newCode=CODE)),
        "Subject": obj(dict(id=UUID, title=TEXT, active=BOOL, version=VERSION)),
        "Zone": obj(
            dict(
                id=UUID,
                label=TEXT,
                place={"type": "integer"},
                active=BOOL,
                version=VERSION,
            )
        ),
        "ZoneCreation": obj(
            dict(place={"type": "integer"}, district=TEXT, sector=TEXT)
        ),
        "SubjectCreate": dict(
            obj(dict(title=dict(TEXT, minLength=2, maxLength=80))),
            additionalProperties=False,
        ),
        "SubjectChange": obj(dict(active=BOOL, version=VERSION)),
        "PrivacyCase": obj(
            dict(
                id=UUID,
                kind=KIND,
                state=TEXT,
                version=VERSION,
                decision=TEXT,
                created=STAMP,
            ),
            optional=("version",),
        ),
        "PrivacyKind": obj(dict(kind=KIND, request_id=UUID), optional=("request_id",)),
        "PrivacyRequest": obj(dict(kind=KIND, code=CODE)),
        "PrivacyDecision": obj(
            dict(
                state=dict(TEXT, enum=["En cours", "Réponse transmise"]),
                version=VERSION,
                decision=dict(TEXT, minLength=1, maxLength=500),
            )
        ),
        "Price": dict(
            obj(
                dict(
                    **amounts,
                    rule=VERSION,
                    offer_version=VERSION,
                    duration={"type": "integer", "enum": [60, 90, 120]},
                    commissionBps=dict(NUMBER, maximum=9999),
                ),
                optional=("commissionBps",),
            ),
            description="Montants en francs CFA (XOF), durée en minutes.",
        ),
        "QuoteRequest": quote,
        "Quote": obj(
            dict(
                id=UUID,
                objective=dict(TEXT, maxLength=160),
                price=ref("Price"),
                start=STAMP,
                expires=STAMP,
            )
        ),
        "BookingRequest": obj(dict(quote=UUID, child=UUID)),
        "BookingReceipt": obj(dict(id=UUID, deadline=STAMP)),
        "WeeklySelection": obj(
            dict(
                version=VERSION,
                total=NUMBER,
                starts=dict(many(STAMP), minItems=1, maxItems=4, uniqueItems=True),
            )
        ),
        "MoveRequest": {
            "oneOf": [
                action("propose", start=STAMP),
                action("accept"),
                action("decline"),
                action("withdraw"),
            ]
        },
        "AssessmentInput": obj(
            dict(
                version=VERSION,
                **{k: GRADE["properties"][k] for k in ("score", "scale", "comment")}
            )
        ),
        "WaitRequest": obj(dict(search=UUID)),
        "PackageRequest": obj(PACKAGE_FIELDS),
        "RefundRequest": obj(dict(version=VERSION, amount=VERSION, reason=MOTIVE)),
        "RefundDecision": obj(dict(version=VERSION, decision=MOTIVE)),
        "MaterialUpload": {
            "oneOf": [
                ref("MaterialText"),
                obj(dict(title=dict(TEXT, minLength=1, maxLength=80), **BINARY_FIELDS)),
            ]
        },
        "MaterialText": obj(
            dict(
                title=dict(TEXT, minLength=1, maxLength=80),
                text=dict(TEXT, minLength=1, maxLength=32768),
            )
        ),
        "MaterialAccess": obj(dict(token=dict(TEXT, minLength=43, maxLength=43))),
        "StatementInput": obj(dict(**PERIOD, csv=dict(TEXT, maxLength=256000))),
        "Booking": booking,
        "BookingAction": action_schema(),
        "ActionReceipt": {
            "oneOf": [
                obj(dict(code=CODE)),
                obj(
                    dict(state=TEXT, version=VERSION, ticket=UUID), optional=("ticket",)
                ),
            ]
        },
        "Message": obj(
            dict(
                id=UUID,
                mine=BOOL,
                version=VERSION,
                hidden=BOOL,
                moderation=dict(REVIEW_CASE, nullable=True),
                text=TEXT,
                read=dict(STAMP, nullable=True),
                created=STAMP,
            )
        ),
        "MessageRequest": obj(
            dict(version=VERSION, text=dict(TEXT, minLength=1, maxLength=1500))
        ),
        "Meeting": obj(
            dict(lat={"type": "number"}, lon={"type": "number"}, instructions=TEXT)
        ),
        "Error": obj(dict(code=TEXT, message=TEXT, request_id=UUID)),
        "InvalidCode": obj(dict(error=TEXT)),
    }


SMS_RESPONSE = obj(dict(delivery=dict(TEXT, enum=["sms"])))
OPERATIONS = {
    ("locations", "get"): (
        "Chercher un nom par préfixe dans GeoNames Côte d’Ivoire",
        None,
        obj(dict(items=many(ref("GeoLocation")))),
    ),
    ("locations/reverse", "post"): (
        "Trouver le repère public le plus proche avec consentement ponctuel",
        "LocalPosition",
        ref("NearestLocation"),
    ),
    ("payments/{id}/receipt", "get"): (
        "Justificatif du parent après confirmation serveur Jèko",
        None,
        obj(
            dict(
                reference=dict(TEXT, pattern="^MP-[A-F0-9]{32}$"),
                confirmed_at=STAMP,
                lesson_at=STAMP,
                amount=VERSION,
                currency=dict(TEXT, enum=["XOF"]),
                method=TEXT,
            )
        ),
    ),
    ("me/packages", "get"): (
        "Lister les forfaits de suivi du foyer",
        None,
        obj(dict(items=many(PACKAGE), subjects=many(TEXT))),
    ),
    ("me/packages", "post"): (
        "Créer un forfait sans prépaiement",
        "PackageRequest",
        PACKAGE,
    ),
    ("me/packages/{id}/close", "post"): (
        "Arrêter le suivi sans annuler les séances",
        None,
        PACKAGE,
    ),
    ("payments/{id}/refunds", "get"): (
        "Suivre les demandes de remboursement de cette séance",
        None,
        REFUND_VIEW,
    ),
    ("payments/{id}/refunds", "post"): (
        "Demander un remboursement sans déclencher de transfert",
        "RefundRequest",
        REFUND_VIEW,
    ),
    ("admin/refunds", "get"): (
        "Lister les remboursements par état et totaliser les montants",
        None,
        obj(
            dict(
                page=VERSION,
                pages=VERSION,
                total=NUMBER,
                amount=NUMBER,
                state=dict(TEXT, enum=["pending", "confirmed", "declined"]),
                items=many(obj(dict(**REFUND_FIELDS, reference=TEXT, version=VERSION))),
            )
        ),
    ),
    ("admin/refunds/{id}/decline", "post"): (
        "Motiver un refus de remboursement",
        "RefundDecision",
        obj(dict(state=dict(TEXT, enum=["declined"]))),
    ),
    ("me/earnings", "get"): (
        "Synthèse des règlements vérifiés de l’enseignant",
        None,
        obj(
            dict(
                gross=NUMBER,
                disputed=NUMBER,
                confirmed=NUMBER,
                pending=NUMBER,
                refunded=NUMBER,
                commission=NUMBER,
                paid=NUMBER,
                remaining=NUMBER,
                currency=dict(TEXT, enum=["XOF"]),
            )
        ),
    ),
    ("admin/reconciliation", "post"): (
        "Comparer un relevé de règlements Jèko réussis en XOF sur 31 jours maximum",
        "StatementInput",
        obj(
            dict(
                **PERIOD,
                fixture=BOOL,
                currency=dict(TEXT, enum=["XOF"]),
                rows=NUMBER,
                verified=NUMBER,
                matched=NUMBER,
                items=many(DIFFERENCE)
            )
        ),
    ),
    ("me/waitlist", "get"): (
        "Lister mes alertes de disponibilité",
        None,
        obj(dict(items=many(WAIT_ENTRY), limit=VERSION)),
    ),
    ("me/waitlist", "post"): (
        "Surveiller une recherche vide sans réserver",
        "WaitRequest",
        WAIT_ENTRY,
    ),
    ("me/waitlist/{id}", "delete"): (
        "Désactiver une alerte",
        None,
        obj(dict(removed=BOOL)),
    ),
    ("materials/{id}", "get"): (
        "Lister les fiches de la séance",
        None,
        obj(
            dict(
                items=many(
                    obj(
                        dict(
                            id=UUID,
                            title=TEXT,
                            created=STAMP,
                            size=NUMBER,
                            format=FILE_FORMAT,
                        ),
                        optional=("format",),
                    )
                ),
                binary_enabled=BOOL,
                max_binary_bytes=VERSION,
                can_upload=BOOL,
                limit=VERSION,
                max_bytes=VERSION,
            )
        ),
    ),
    ("materials/{id}", "post"): (
        "Partager une fiche texte ou un document analysé",
        "MaterialUpload",
        obj(dict(id=UUID)),
    ),
    ("materials/{id}/access", "post"): (
        "Autoriser une lecture de la fiche pendant 60 secondes",
        None,
        obj(dict(access_token=TEXT, expires=STAMP)),
    ),
    ("materials/{id}/download", "post"): (
        "Lire une fiche avec une autorisation à usage unique",
        "MaterialAccess",
        {
            "oneOf": [
                obj(dict(filename=TEXT, text=TEXT)),
                obj(dict(filename=TEXT, **BINARY_FIELDS)),
            ]
        },
    ),
    ("materials/{id}/remove", "delete"): (
        "Retirer la fiche de la séance",
        None,
        obj(dict(removed=BOOL)),
    ),
    ("bookings/{id}/weekly", "get"): (
        "Prévisualiser les quatre semaines suivantes",
        None,
        obj(
            dict(
                version=VERSION,
                price=ref("Price"),
                items=many(obj(dict(start=STAMP, available=BOOL, reason=TEXT))),
            )
        ),
    ),
    ("bookings/{id}/weekly", "post"): (
        "Envoyer uniquement les demandes hebdomadaires choisies",
        "WeeklySelection",
        obj(
            dict(
                items=many(obj(dict(id=UUID, start=STAMP, deadline=STAMP))),
                total=NUMBER,
            )
        ),
    ),
    ("bookings/{id}/reschedule", "post"): (
        "Proposer, accepter, refuser ou retirer un report",
        "MoveRequest",
        obj(dict(version=VERSION, start=STAMP, state=TEXT, reschedule=MOVE)),
    ),
    ("bookings/{id}/assessment", "get"): (
        "Historique autorisé des notes par matière et barème",
        None,
        obj(
            dict(
                subject=TEXT,
                version=VERSION,
                can_record=BOOL,
                current=dict(GRADE, nullable=True),
                history=many(GRADE),
            )
        ),
    ),
    ("bookings/{id}/assessment", "post"): (
        "Enregistrer une évaluation après le cours",
        "AssessmentInput",
        obj(dict(version=VERSION, recorded=BOOL)),
    ),
    ("bookings/{id}/contact", "get"): (
        "Coordonnées du répétiteur réservées au parent pendant un engagement confirmé",
        None,
        obj(dict(name=TEXT, phone=TEXT)),
    ),
    ("admin/accounts", "get"): (
        "Filtrer les comptes par référence et droits",
        None,
        obj(
            dict(
                page=VERSION, pages=VERSION, total=NUMBER, items=many(ref("AccountRow"))
            )
        ),
    ),
    ("admin/accounts/{id}/history", "get"): (
        "Consulter les 20 dernières interventions sur les accès du compte",
        None,
        many(
            obj(
                dict(created=dict(TEXT, format="date-time"), agent=TEXT, operation=TEXT)
            )
        ),
    ),
    ("admin/accounts/{id}/actions", "post"): (
        "Gérer les accès et révoquer les sessions",
        "AccountAction",
        ref("AccountRow"),
    ),
    ("me/favorites", "get"): (
        "Retrouver ses profils favoris sans présence ni localisation",
        None,
        obj(
            dict(
                limit=VERSION,
                items=many(
                    obj(
                        dict(
                            tutor=UUID,
                            available=BOOL,
                            name=TEXT,
                            language=TEXT,
                            bio=TEXT,
                            badges=many(obj(dict(label=TEXT, scope=TEXT))),
                            offers=many(obj(dict(**OFFER, id=UUID, prices=PRICES))),
                            professional=ref("ProfessionalFields"),
                        ),
                        optional=(
                            "name",
                            "language",
                            "bio",
                            "badges",
                            "offers",
                            "professional",
                        ),
                    )
                ),
            )
        ),
    ),
    ("me/favorites", "post"): (
        "Retenir un profil visible dans sa recherche",
        "FavoriteInput",
        obj(dict(tutor=UUID, saved=BOOL)),
    ),
    ("me/favorites/{id}", "delete"): (
        "Retirer un répétiteur de ses favoris",
        None,
        obj(dict(tutor=UUID, saved=BOOL)),
    ),
    ("me/privacy/{id}/export", "post"): (
        "Récupérer sa copie personnelle après traitement et nouvelle vérification",
        "ExportCode",
        obj(
            dict(
                schema=dict(TEXT, enum=["minprof.personal.v1"]),
                generated_at=STAMP,
                account=obj(dict(name=TEXT, phone=TEXT, roles=many(TEXT))),
                calendar={"type": "object"},
                scope=TEXT,
                **{
                    key: many({"type": "object"})
                    for key in (
                        "learners",
                        "consents",
                        "addresses",
                        "bookings",
                        "offers",
                        "requests",
                        "documents",
                    )
                }
            )
        ),
    ),
    ("admin/coverage", "get"): (
        "Couverture des recherches des groupes publiables",
        None,
        obj(
            dict(
                start=dict(TEXT, format="date"),
                end=dict(TEXT, format="date"),
                fixture=BOOL,
                threshold=VERSION,
                areas=many(TEXT),
                subjects=many(TEXT),
                totals=obj(COVERAGE_METRICS),
                items=many(obj(dict(area=TEXT, subject=TEXT, **COVERAGE_METRICS))),
            )
        ),
    ),
    ("admin/finance", "get"): (
        "Synthèse et règlements en francs CFA par période",
        None,
        ref("FinanceOverview"),
    ),
    ("auth/challenges", "post"): (
        "Demander un code par téléphone",
        "PhoneTarget",
        SMS_RESPONSE,
    ),
    ("auth/verify", "post"): (
        "Confirmer le numéro de téléphone",
        "PhoneLogin",
        obj(dict(role=TEXT, token=TEXT), optional=("token",)),
    ),
    ("me/email", "get"): ("Lire son adresse de contact", None, ref("ContactEmail")),
    ("me/email", "delete"): (
        "Retirer son adresse de contact",
        None,
        ref("ContactEmail"),
    ),
    ("me/email/challenge", "post"): (
        "Envoyer un code par courriel",
        "EmailRequest",
        obj(dict(id=UUID, expires=STAMP)),
    ),
    ("me/email/verify", "post"): (
        "Vérifier son adresse de contact",
        "EmailProof",
        ref("ContactEmail"),
    ),
    ("payments/{id}/jeko", "post"): (
        "Créer la demande de paiement de cette séance",
        "CheckoutRequest",
        ref("Checkout"),
    ),
    ("payments/{id}/jeko", "get"): (
        "Relire le statut vérifié sur le serveur",
        None,
        ref("Checkout"),
    ),
    ("admin/applications/{id}/decision", "post"): (
        "Décider sur les pièces à jour après consultation",
        "VerificationDecision",
        obj({}),
    ),
    ("admin/applications", "get"): (
        "Dossiers du vérificateur",
        None,
        many(
            obj(
                dict(
                    id=UUID,
                    name=TEXT,
                    bio=TEXT,
                    reason=TEXT,
                    language=TEXT,
                    approved=BOOL,
                    version=VERSION,
                    docs=many(obj(dict(id=UUID, kind=TEXT, created=STAMP))),
                )
            )
        ),
    ),
    ("admin/tickets", "get"): (
        "Dossiers attribués et réponses aux absences",
        None,
        many(
            obj(
                dict(
                    id=UUID,
                    reason=TEXT,
                    kind=TEXT,
                    reply=TEXT,
                    replied_at=dict(STAMP, nullable=True),
                    version=VERSION,
                    priority=BOOL,
                    state=TEXT,
                    history=many(obj(dict(action=TEXT, created=STAMP))),
                )
            )
        ),
    ),
    ("household/learners/{id}", "put"): (
        "Modifier le niveau et la fiche d’un enfant de son foyer",
        "LearnerUpdate",
        obj(dict(id=UUID)),
    ),
    ("searches", "post"): (
        "Chercher une combinaison enseignée",
        "SearchFilters",
        ref("SearchSnapshot"),
    ),
    ("searches/{id}", "get"): (
        "Actualiser les offres et les zones visibles",
        None,
        ref("SearchSnapshot"),
    ),
    ("me/application-draft", "get"): (
        "Relire son brouillon enseignant privé",
        None,
        ref("ApplicationDraft"),
    ),
    ("me/application-draft", "put"): (
        "Sauvegarder les trois rubriques sans modifier le profil",
        "ApplicationDraft",
        ref("ApplicationDraft"),
    ),
    ("tutors/applications", "post"): (
        "Envoyer la version relue au vérificateur",
        "ApplicationSubmission",
        obj({}),
    ),
    ("searches/{id}/profile", "get"): (
        "Consulter le catalogue public d’une offre visible",
        None,
        obj(
            dict(
                offer=UUID,
                tutor=UUID,
                name=TEXT,
                bio=TEXT,
                language=TEXT,
                badges=many(obj(dict(label=TEXT, scope=TEXT))),
                offers=many(obj(dict(**OFFER, id=UUID, prices=PRICES))),
                activityRates=obj(
                    dict(
                        punctuality=dict(NUMBER, maximum=100),
                        response=dict(NUMBER, maximum=100),
                    ),
                    optional=("punctuality", "response"),
                ),
                professional=ref("ProfessionalFields"),
            ),
            optional=("professional", "activityRates"),
        ),
    ),
    ("me/offers/preview", "post"): (
        "Simuler les tarifs par durée sans publier",
        "OfferInput",
        obj(
            dict(
                **OFFER,
                prices=PRICES,
                radius=RADIUS,
                published=dict(BOOL, enum=[False])
            )
        ),
    ),
    ("me/offers", "put"): ("Enregistrer une offre", "OfferInput", obj(dict(id=UUID))),
    ("messages/cases", "get"): (
        "Relire les décisions concernant ses propres messages",
        None,
        many(REVIEW_CASE),
    ),
    ("messages/{id}/report", "post"): (
        "Signaler le message reçu",
        "ReviewReason",
        REVIEW_CASE,
    ),
    ("messages/{id}/appeal", "post"): (
        "Demander le réexamen du dossier de son message",
        "ReviewReason",
        REVIEW_CASE,
    ),
    ("admin/messages", "get"): (
        "Lire uniquement les messages signalés attribués à l’agent",
        None,
        many(
            obj(dict(**REVIEW_CASE["properties"], text=TEXT, reason=TEXT, appeal=TEXT))
        ),
    ),
    ("admin/messages/{id}", "post"): (
        "Statuer sur un message ou son recours",
        "ReviewDecision",
        REVIEW_CASE,
    ),
    ("me/calendar", "put"): (
        "Remplacer son agenda avec la version calendar_version de GET me",
        "CalendarChange",
        obj(dict(version=VERSION)),
    ),
    ("consents", "post"): (
        "Enregistrer une décision pour une seule finalité",
        "ConsentChoice",
        obj({}),
    ),
    ("consents", "get"): (
        "Relire les choix du compte",
        None,
        many(obj(dict(created=STAMP, purpose=TEXT, version=VERSION, granted=BOOL))),
    ),
    ("searches/{id}/slots", "get"): (
        "Proposer des créneaux sur sept jours pour une offre visible",
        None,
        obj(
            dict(
                offer=UUID,
                timezone=TEXT,
                duration={"type": "integer"},
                total={"type": "integer"},
                slots=dict(many(STAMP), maxItems=21),
            )
        ),
    ),
    ("reviews/{id}/report", "post"): (
        "Signaler l’avis de la séance comme répétiteur",
        "ReviewReason",
        REVIEW_CASE,
    ),
    ("reviews/{id}/appeal", "post"): (
        "Demander un réexamen du dossier comme auteur",
        "ReviewReason",
        REVIEW_CASE,
    ),
    ("admin/reviews", "get"): (
        "Lister les dossiers attribués à l’assistance",
        None,
        many(
            obj(
                dict(
                    **REVIEW_CASE["properties"],
                    rating={"type": "integer"},
                    review=TEXT,
                    reason=TEXT,
                    appeal=TEXT
                )
            )
        ),
    ),
    ("admin/reviews/{id}", "post"): (
        "Décider du masquage ou du rétablissement",
        "ReviewDecision",
        REVIEW_CASE,
    ),
    ("admin/education", "get"): (
        "Lire les indicateurs nationaux de Côte d’Ivoire comme administrateur",
        None,
        obj(
            dict(
                country=TEXT,
                source=TEXT,
                source_url=TEXT,
                license=TEXT,
                cached=BOOL,
                retrieved_at=dict(TEXT, format="date"),
                indicators=many(SERIES),
            )
        ),
    ),
    ("me/phone/challenge", "post"): (
        "Demander deux codes de changement de numéro",
        "PhoneTarget",
        {
            "oneOf": [
                obj(dict(id=UUID, oldCode=CODE, newCode=CODE, expires=STAMP)),
                obj(dict(id=UUID, delivery=dict(TEXT, enum=["sms"]), expires=STAMP)),
            ]
        },
    ),
    ("me/phone", "post"): (
        "Confirmer le changement et révoquer les autres sessions",
        "PhoneProof",
        obj(
            dict(
                changed=BOOL,
                simulatedNotice=BOOL,
                revoked={"type": "integer", "minimum": 0},
            )
        ),
    ),
    ("admin/zones", "get"): ("Secteurs de desserte ajoutés", None, many(ref("Zone"))),
    ("admin/zones", "post"): (
        "Ouvrir un secteur du catalogue national",
        "ZoneCreation",
        ref("Zone"),
    ),
    ("admin/zones/{id}", "post"): (
        "Suspendre ou réactiver un secteur",
        "SubjectChange",
        ref("Zone"),
    ),
    ("admin/subjects", "post"): (
        "Ajouter une matière active",
        "SubjectCreate",
        ref("Subject"),
    ),
    ("admin/subjects", "get"): (
        "Consulter le catalogue administratif",
        None,
        many(ref("Subject")),
    ),
    ("admin/subjects/{id}", "post"): (
        "Modifier la disponibilité d’une matière",
        "SubjectChange",
        ref("Subject"),
    ),
    ("admin/audit", "get"): (
        "Filtrer le journal du personnel",
        None,
        obj(
            dict(
                items=many(obj(dict(created=STAMP, agent=TEXT, operation=TEXT))),
                agents=many(obj(dict(id=UUID, name=TEXT))),
                operations=many(TEXT),
                truncated=BOOL,
            )
        ),
    ),
    ("me/sessions", "get"): (
        "Lister ses sessions actives",
        None,
        many(obj(dict(id=UUID, role=TEXT, current=BOOL, created=STAMP, expires=STAMP))),
    ),
    ("me/sessions/{id}", "delete"): ("Révoquer une autre session", None, obj({})),
    ("me/privacy/challenge", "post"): (
        "Obtenir un code lié à la session et au motif, avec request_id pour récupérer une copie",
        "PrivacyKind",
        SMS_RESPONSE,
    ),
    ("me/privacy", "post"): (
        "Déposer une demande sans suppression automatique",
        "PrivacyRequest",
        obj(dict(id=UUID, state=TEXT)),
    ),
    ("me/privacy", "get"): (
        "Lire les règles de conservation et ses demandes",
        None,
        obj(dict(retention=TEXT, requests=many(ref("PrivacyCase")))),
    ),
    ("admin/privacy", "get"): (
        "Lister les demandes attribuées à l’agent",
        None,
        many(ref("PrivacyCase")),
    ),
    ("admin/privacy/{id}", "post"): (
        "Consigner la décision de l’agent",
        "PrivacyDecision",
        obj(dict(state=TEXT)),
    ),
    ("quotes", "post"): (
        "Créer un devis privé valable cinq minutes",
        "QuoteRequest",
        ref("Quote"),
    ),
    ("bookings", "post"): (
        "Demander une séance pour l’enfant du devis",
        "BookingRequest",
        ref("BookingReceipt"),
    ),
    ("bookings", "get"): (
        "Lister ses séances selon le rôle actif",
        None,
        many(ref("Booking")),
    ),
    ("bookings/{id}/actions", "post"): (
        "Appliquer une transition à la version courante",
        "BookingAction",
        ref("ActionReceipt"),
    ),
    ("bookings/{id}/meeting", "get"): (
        "Lire le rendez-vous dans la fenêtre autorisée au répétiteur affecté",
        None,
        ref("Meeting"),
    ),
    ("bookings/{id}/messages", "get"): (
        "Lire le fil entre adultes",
        None,
        many(ref("Message")),
    ),
    ("bookings/{id}/messages", "post"): (
        "Envoyer un message privé",
        "MessageRequest",
        ref("ActionReceipt"),
    ),
}
ERRORS = {
    401: "Session expirée ou absente",
    403: "Accès interdit",
    404: "Objet privé introuvable",
    409: "Conflit de version, créneau ou commande",
    410: "Échéance dépassée",
    422: "Données invalides",
    429: "Limite de tentatives atteinte",
    503: "Service indisponible",
}


# Les paramètres d'une mutation ne doivent pas hériter des filtres de lecture.
DAY = dict(TEXT, format="date")
MONTH = dict(TEXT, pattern="^[0-9]{4}-(0[1-9]|1[0-2])$")
RANGE = dict(start=DAY, end=DAY)
CMS_FILTERS = dict(page=VERSION, kind=TEXT, q=TEXT, slug=TEXT)
CAREER_FILTERS = dict(
    page=VERSION, kind=TEXT, q=TEXT, area=TEXT, subject=TEXT, qualification=TEXT
)
PERIOD = dict(
    period=dict(TEXT, enum=["week", "month", "year"]), year=dict(VERSION, minimum=2000)
)
READ_FILTERS = {
    "me/search-history": dict(before=UUID),
    "me/library": dict(page=VERSION, kind=TEXT),
    "me/library/{id}": dict(
        answers=dict(TEXT, enum=["1"]), offline=dict(TEXT, enum=["1"])
    ),
    "household/learners/{id}/details": dict(page=VERSION),
    "school/learners/{id}": dict(PERIOD, export=dict(TEXT, enum=["pdf"])),
    "school/lessons/{id}": PERIOD,
    "admin/insights": dict(RANGE, export=dict(TEXT, enum=["pdf", "xlsx"])),
    "admin/reservations": dict(
        RANGE,
        page=VERSION,
        subject=TEXT,
        state=TEXT,
        flag=dict(
            TEXT,
            enum=[
                "absence",
                "dispute",
                "delay",
                "rescheduled",
                "pending",
                "online",
                "report",
                "package",
                "weekly",
                "extension",
                "extended",
            ],
        ),
    ),
    "admin/contact": dict(page=VERSION, state=TEXT),
    "public/cms": CMS_FILTERS,
    "cms": CMS_FILTERS,
    "admin/cms": CMS_FILTERS,
    "admin/cms/{id}": dict(page=VERSION),
    "careers": dict(CAREER_FILTERS, state=TEXT, favorites=dict(TEXT, enum=["1"])),
    "career-applications": dict(CAREER_FILTERS, years=NUMBER, diploma=TEXT),
    "me/budget": dict(page=VERSION, month=MONTH),
}

TOKEN = dict(TEXT, pattern="^[a-f0-9]{40}$")
DOC = {"type": "object"}
RESERVATION_AGENDA = obj(
    dict(
        fixture=BOOL,
        start=DAY,
        end=DAY,
        page=VERSION,
        pages=VERSION,
        states=many(TEXT),
        subjects=many(TEXT),
        stats=obj(
            dict(
                total=NUMBER,
                pending=NUMBER,
                confirmed=NUMBER,
                finished=NUMBER,
                cancelled=NUMBER,
                weekly=dict(
                    NUMBER,
                    description="Dates créées via le parcours hebdomadaire et tracées, hors séance source.",
                ),
                weeklyConfirmed=NUMBER,
                weeklyFinished=NUMBER,
                weeklyCancelled=NUMBER,
                extensionLessons=dict(
                    NUMBER,
                    description="Séances avec proposition, tous états confondus.",
                ),
                extensionPending=NUMBER,
                extensionAccepted=NUMBER,
                extensionMinutes=dict(
                    NUMBER,
                    description="Minutes gratuites acceptées, sans mesure de la durée effectuée.",
                ),
            )
        ),
        items=many(
            obj(
                dict(
                    start=STAMP,
                    requested=STAMP,
                    state=TEXT,
                    subject=TEXT,
                    grade=TEXT,
                    duration=NUMBER,
                    report=BOOL,
                    delay=BOOL,
                    absence=BOOL,
                    dispute=BOOL,
                    pending=BOOL,
                    online=BOOL,
                    history=many(obj(dict(action=TEXT, role=TEXT, date=STAMP))),
                    closed=dict(STAMP, nullable=True),
                )
            )
        ),
    )
)
QUESTIONS = many(
    obj(
        dict(
            prompt=TEXT, choices=dict(many(TEXT), minItems=2, maxItems=6), answer=NUMBER
        )
    )
)
RESOURCE = dict(
    title=TEXT,
    subject=TEXT,
    grade=TEXT,
    body=TEXT,
    kind=TEXT,
    questions=QUESTIONS,
    correction=TEXT,
)
CMS_FIELDS = dict(title=TEXT, description=TEXT, body=TEXT)
PRIVATE_FIELDS = obj(
    dict(
        first_name=TEXT,
        age=dict(VERSION, nullable=True, maximum=99),
        school=TEXT,
        level=TEXT,
        stream=TEXT,
        difficulties=TEXT,
        bulletin=TEXT,
        goals=TEXT,
        availability=TEXT,
        preferences=TEXT,
    )
)
NEW_SCHEMAS = {
    "LearnerDetails": obj(dict(version=NUMBER, fields=PRIVATE_FIELDS)),
    "BudgetLimit": obj(
        dict(version=NUMBER, amount=dict(NUMBER, maximum=10**9), alert=BOOL)
    ),
    "TeachingResource": obj(RESOURCE),
    "TeachingUpdate": obj(dict(RESOURCE, version=VERSION)),
    "FamilyResult": {
        "oneOf": [
            obj(dict(csv=TEXT)),
            obj(
                dict(
                    token=TOKEN,
                    day=DAY,
                    subject=TEXT,
                    kind=dict(TEXT, enum=["Examen", "Devoir", "Interrogation"]),
                    score={"type": "number", "nullable": True, "minimum": 0},
                    weight={"type": "number", "minimum": 0.01, "maximum": 100},
                    scale=dict(VERSION, maximum=1000),
                    comment=TEXT,
                )
            ),
        ]
    },
    "LessonRevision": obj(dict(token=TOKEN, comment=TEXT, revision=NUMBER)),
    "ContactMessage": obj(
        dict(
            email=dict(TEXT, format="email"),
            subject=dict(TEXT, maxLength=100),
            message=dict(TEXT, minLength=10, maxLength=2000),
            consent=dict(BOOL, enum=[True]),
        )
    ),
    "ContactTransition": obj(
        dict(version=VERSION, state=dict(TEXT, enum=["active", "closed", "spam"]))
    ),
    "NewPage": obj(dict(CMS_FIELDS, kind=TEXT, slug=TEXT)),
    "PageTransition": {
        "oneOf": [
            obj(dict(CMS_FIELDS, version=VERSION, action=dict(TEXT, enum=["save"]))),
            obj(
                dict(
                    version=VERSION, action=dict(TEXT, enum=["publish"]), number=VERSION
                )
            ),
            obj(dict(version=VERSION, action=dict(TEXT, enum=["withdraw"]))),
        ]
    },
    "CareerDraft": obj(
        dict(
            kind=dict(TEXT, enum=["job", "course", "webinar"]),
            title=TEXT,
            school=TEXT,
            area=TEXT,
            subject=TEXT,
            qualification=TEXT,
            description=TEXT,
            deadline=DAY,
            chapters=many(TEXT),
        )
    ),
    "CareerAction": obj(
        dict(
            action=dict(TEXT, enum=["publish", "archive", "favorite", "apply"]),
            enabled=BOOL,
            diploma=TEXT,
            years=NUMBER,
            cv=TEXT,
        ),
        optional=("enabled", "diploma", "years", "cv"),
    ),
    "CareerSubscription": obj(dict(enabled=BOOL)),
    "ApplicationAction": obj(
        dict(
            action=dict(
                TEXT,
                enum=["advance", "cv", "interview", "certify", "accepted", "declined"],
            ),
            version=VERSION,
            interview=STAMP,
        ),
        optional=("version", "interview"),
    ),
}

NEW_OPERATIONS = {
    ("me/search-history", "get"): (
        "Critères récents de la session parent",
        None,
        obj(dict(items=many(DOC), next=dict(UUID, nullable=True))),
    ),
    ("me/search-history", "delete"): (
        "Effacer les recherches récentes",
        None,
        obj(dict(cleared=BOOL)),
    ),
    ("household/learners/{id}/details", "get"): (
        "Fiche familiale privée et historique",
        None,
        obj(dict(fields=PRIVATE_FIELDS, version=NUMBER, history=many(DOC))),
    ),
    ("household/learners/{id}/details", "put"): (
        "Modifier la fiche familiale",
        "LearnerDetails",
        obj(dict(version=NUMBER)),
    ),
    ("me/budget", "get"): ("Dépenses nettes et prévisions en XOF", None, DOC),
    ("me/budget", "put"): ("Plafond mensuel et alerte", "BudgetLimit", DOC),
    ("me/library", "get"): (
        "Bibliothèque du répétiteur",
        None,
        obj(dict(items=many(DOC), more=BOOL)),
    ),
    ("me/library", "post"): ("Créer une ressource privée", "TeachingResource", DOC),
    ("me/library/{id}", "get"): ("Consulter une ressource privée", None, DOC),
    ("me/library/{id}", "put"): (
        "Modifier une ressource privée",
        "TeachingUpdate",
        DOC,
    ),
    ("school/learners/{id}", "get"): (
        "Résultats, rapports et assiduité par enfant ou PDF des notes",
        None,
        {
            "oneOf": [
                obj(
                    dict(
                        start=DAY,
                        end=DAY,
                        updated=STAMP,
                        stats=many(DOC),
                        grades=many(DOC),
                        reports=many(DOC),
                        attendance=obj(
                            dict(
                                completed=NUMBER,
                                cancelled=NUMBER,
                                other=NUMBER,
                                disputes=NUMBER,
                                absences=NUMBER,
                                rows=many(
                                    obj(
                                        dict(
                                            lesson=UUID,
                                            start=STAMP,
                                            subject=TEXT,
                                            state=TEXT,
                                            dispute=BOOL,
                                            absence=BOOL,
                                        )
                                    )
                                ),
                            )
                        ),
                    )
                ),
                obj(dict(content=dict(TEXT, format="byte"))),
            ]
        },
    ),
    ("school/learners/{id}", "post"): (
        "Saisir une note ou importer un bulletin CSV",
        "FamilyResult",
        DOC,
    ),
    ("school/lessons/{id}", "get"): ("Suivi des séances attribuées", None, DOC),
    ("school/lessons/{id}", "post"): (
        "Compléter le rapport d’une séance",
        "LessonRevision",
        DOC,
    ),
    ("admin/insights", "get"): (
        "Indicateurs agrégés ou export en base64",
        None,
        {"oneOf": [
            obj(dict(content=TEXT, fixture=BOOL)),
            obj(dict(parentActivity=obj(dict(
                threshold=VERSION,
                hasParents=BOOL,
                recency=dict(obj(dict(empty=NUMBER,recent=NUMBER,occasional=NUMBER,inactive=NUMBER)),nullable=True),
                frequency=dict(obj(dict(empty=NUMBER,once=NUMBER,returning=NUMBER,regular=NUMBER)),nullable=True),
            )))),
        ]},
    ),
    ("admin/reservations", "get"): (
        "Supervision des réservations et totaux filtrés sur toutes les pages",
        None,
        RESERVATION_AGENDA,
    ),
    ("public/contact", "post"): (
        "Déposer une demande de contact",
        "ContactMessage",
        obj(dict(id=UUID)),
    ),
    ("admin/contact", "get"): ("File de contact sans données privées", None, DOC),
    ("admin/contact/{id}", "get"): ("Consulter une demande de contact", None, DOC),
    ("admin/contact/{id}", "post"): (
        "Traiter une demande de contact",
        "ContactTransition",
        DOC,
    ),
    ("public/cms", "get"): ("Publications publiques", None, DOC),
    ("cms", "get"): ("Ressources publiées", None, DOC),
    ("admin/cms", "get"): ("Contenus et brouillons", None, DOC),
    ("admin/cms", "post"): ("Créer un brouillon", "NewPage", DOC),
    ("admin/cms/{id}", "get"): ("Historique des versions", None, DOC),
    ("admin/cms/{id}", "post"): ("Réviser, publier ou retirer", "PageTransition", DOC),
    ("careers", "get"): ("Offres et formations", None, DOC),
    ("careers", "post"): ("Préparer une annonce", "CareerDraft", DOC),
    ("careers/{id}", "post"): (
        "Gestion ou candidature selon le rôle",
        "CareerAction",
        DOC,
    ),
    ("careers/subscription", "post"): ("Préférences emploi", "CareerSubscription", DOC),
    ("career-applications", "get"): ("Dossiers de candidature autorisés", None, DOC),
    ("career-applications/{id}", "post"): (
        "Traiter ou suivre un dossier",
        "ApplicationAction",
        DOC,
    ),
}
PLAN_FIELDS = dict(
    name=TEXT,
    tier=dict(TEXT, enum=["Gratuit", "Premium", "Professionnel"]),
    published=BOOL,
    sponsor=TEXT,
    coupon=TEXT,
    price=dict(NUMBER, maximum=10**9),
    days=dict(VERSION, maximum=366),
    trial=dict(NUMBER, maximum=90),
    discount=dict(NUMBER, maximum=99),
    hours=dict(NUMBER, maximum=1000),
    children=dict(VERSION, maximum=50),
)
CITY_ID = dict(NUMBER, nullable=True)
RECORD = obj(dict(id=UUID, version=VERSION))
PAGE_ITEMS = obj(dict(items=many(DOC), more=BOOL))
NEW_SCHEMAS.update(
    {
        "PlanDraft": obj(PLAN_FIELDS),
        "PlanUpdate": obj(dict(PLAN_FIELDS, version=VERSION)),
        "PlanEnrollment": obj(
            dict(
                plan=UUID,
                version=VERSION,
                mode=dict(TEXT, enum=["free", "trial", "quote"]),
                coupon=TEXT,
            )
        ),
        "PlanCancellation": obj(dict(version=VERSION)),
        "CampaignDraft": obj(
            dict(
                title=dict(TEXT, maxLength=100),
                body=dict(TEXT, maxLength=3000),
                audience=dict(TEXT, enum=["all", "parent", "teacher"]),
                category=dict(TEXT, enum=["newsletter", "announcement"]),
                city=CITY_ID,
                start=dict(STAMP, nullable=True),
                end=dict(STAMP, nullable=True),
            )
        ),
        "CampaignConsent": obj(
            dict(
                city=CITY_ID,
                version=dict(UUID, nullable=True),
                newsletter=BOOL,
                announcement=BOOL,
            )
        ),
        "CampaignOpen": obj(dict(action=dict(TEXT, enum=["open"]))),
        "CampaignCancel": obj(dict(action=dict(TEXT, enum=["cancel"]))),
    }
)
for endpoint in ("admin/plans", "me/plans", "admin/campaigns", "campaigns"):
    READ_FILTERS[endpoint] = dict(page=VERSION)
NEW_OPERATIONS.update(
    {
        ("admin/plans", "get"): (
            "Formules et statistiques d’adhésion",
            None,
            PAGE_ITEMS,
        ),
        ("admin/plans", "post"): ("Créer une formule", "PlanDraft", RECORD),
        ("admin/plans/{id}", "put"): (
            "Publier une révision de formule",
            "PlanUpdate",
            RECORD,
        ),
        ("me/plans", "get"): ("Formules disponibles et historique", None, PAGE_ITEMS),
        ("me/plans", "post"): (
            "Choisir une formule gratuite, un essai ou un devis sans débit",
            "PlanEnrollment",
            RECORD,
        ),
        ("me/plans/{id}/cancel", "post"): (
            "Annuler une adhésion ou un devis",
            "PlanCancellation",
            RECORD,
        ),
        ("admin/campaigns", "get"): (
            "Calendrier de diffusion et lectures",
            None,
            PAGE_ITEMS,
        ),
        ("admin/campaigns", "post"): (
            "Créer un modèle ou programmer une diffusion",
            "CampaignDraft",
            obj(dict(id=UUID)),
        ),
        ("admin/campaigns/{id}", "post"): (
            "Retirer une campagne",
            "CampaignCancel",
            obj(dict(id=UUID)),
        ),
        ("campaigns", "get"): ("Annonces selon les préférences", None, PAGE_ITEMS),
        ("campaigns", "post"): (
            "Enregistrer ou retirer son consentement",
            "CampaignConsent",
            PAGE_ITEMS,
        ),
        ("campaigns/{id}", "post"): (
            "Lire une annonce autorisée",
            "CampaignOpen",
            obj(dict(body=TEXT)),
        ),
    }
)
PRO_FIELDS = obj(
    dict(
        title=dict(TEXT, maxLength=80),
        presentation=dict(TEXT, maxLength=500),
        degree=dict(TEXT, maxLength=120),
        certifications=dict(TEXT, maxLength=180),
        methods=dict(TEXT, maxLength=400),
        streams=dict(TEXT, maxLength=100),
        languages=dict(TEXT, maxLength=100),
        career=dict(TEXT, maxLength=400),
        years=dict(NUMBER, nullable=True, maximum=80),
    )
)
PRO_DATA = dict(version=NUMBER, published=BOOL, fields=ref("ProfessionalFields"))
PRO_OUTPUT = obj(
    dict(
        PRO_DATA,
        approved=BOOL,
        completion=dict(NUMBER, maximum=100),
        stats=obj(dict(lessons=NUMBER, offers=NUMBER)),
    )
)
READ_FILTERS.update(
    {
        "household/learners/{id}/grades": dict(page=VERSION),
        "me/homework": dict(
            page=VERSION,
            filter=dict(
                TEXT, enum=["all", "available", "pending", "late", "done", "corrected"]
            ),
        ),
        "me/price-history": dict(
            page=VERSION,
            kind=dict(TEXT, enum=["created", "edited", "paused", "resumed"]),
            q=dict(TEXT, minLength=1, maxLength=80),
        ),
    }
)
NEW_SCHEMAS.update(
    {
        "ProfessionalFields": PRO_FIELDS,
        "ProfessionalUpdate": obj(PRO_DATA),
        "GuardianInvite": obj(dict(child=UUID, phone=TEXT)),
        "GuardianAcceptance": obj(dict(code=TEXT)),
        "GuardianWithdrawal": obj(dict(action=dict(TEXT, enum=["revoke"]))),
        "HomeworkAction": dict(
            oneOf=[
                obj(
                    dict(
                        version=NUMBER,
                        action=dict(TEXT, enum=["assign"]),
                        text=dict(TEXT, minLength=1, maxLength=1200),
                        due=DAY,
                    )
                ),
                obj(
                    dict(
                        version=NUMBER,
                        action=dict(TEXT, enum=["done", "correct"]),
                        text=dict(TEXT, maxLength=1200),
                    )
                ),
            ]
        ),
    }
)
NEW_OPERATIONS.update(
    {
        ("me/professional", "get"): (
            "Fiche professionnelle du répétiteur",
            None,
            PRO_OUTPUT,
        ),
        ("me/professional", "put"): (
            "Modifier, publier ou retirer la fiche",
            "ProfessionalUpdate",
            PRO_OUTPUT,
        ),
        ("me/guardians", "get"): (
            "Partages familiaux accessibles",
            None,
            obj(dict(children=many(DOC), items=many(DOC))),
        ),
        ("me/guardians", "post"): (
            "Inviter un responsable pour un enfant",
            "GuardianInvite",
            obj(dict(id=UUID, code=TEXT, expires=STAMP)),
        ),
        ("me/guardians/accept", "post"): (
            "Accepter une invitation à usage unique",
            "GuardianAcceptance",
            obj(dict(id=UUID)),
        ),
        ("me/guardians/{id}", "get"): (
            "Synthèse familiale des 30 derniers jours",
            None,
            obj(dict(completed=NUMBER, assessed=NUMBER, updated=STAMP)),
        ),
        ("me/guardians/{id}", "post"): (
            "Révoquer le partage familial",
            "GuardianWithdrawal",
            obj(dict(revoked=BOOL)),
        ),
        ("me/price-history", "get"): (
            "Historique personnel des tarifs et déplacements",
            None,
            PAGE_ITEMS,
        ),
        ("me/homework", "get"): (
            "Devoirs des séances autorisées",
            None,
            obj(
                dict(
                    items=many(DOC),
                    page=VERSION,
                    pages=VERSION,
                    updated=STAMP,
                    today=DAY,
                )
            ),
        ),
        ("me/homework/{id}", "post"): (
            "Donner, remettre ou corriger un devoir de séance",
            "HomeworkAction",
            obj(dict(version=VERSION)),
        ),
        ("household/learners/{id}/grades", "get"): (
            "Parcours scolaire de l’enfant",
            None,
            obj(
                dict(
                    grade=TEXT,
                    page=VERSION,
                    pages=VERSION,
                    items=many(obj(dict(created=STAMP, previous=TEXT, grade=TEXT))),
                )
            ),
        ),
        ("admin/platform-status/retry-inbox", "post"): (
            "Reprogrammer au plus 100 signaux de notification en échec",
            "RetryInbox",
            obj(dict(queued=NUMBER)),
        ),
        ("admin/platform-status", "get"): (
            "État technique et configuration des intégrations",
            None,
            obj(
                dict(
                    updated=STAMP,
                    environment=TEXT,
                    database=obj(
                        dict(
                            latencyMs=NUMBER,
                            postgis=BOOL,
                            btreeGist=BOOL,
                            applied=NUMBER,
                            pending=NUMBER,
                        )
                    ),
                    configured=obj(dict(redis=BOOL, sms=BOOL, email=BOOL, jeko=BOOL)),
                    attention=obj(
                        dict(payments=NUMBER, tickets=NUMBER, unassigned=NUMBER, inboxFailed=NUMBER)
                    ),
                )
            ),
        ),
    }
)

NEW_OPERATIONS["admin/accounts/{id}/sessions", "get"] = (
    "Sessions actives du compte, les 50 plus récentes",
    None,
    obj(
        dict(
            more=BOOL,
            items=many(
                obj(dict(reference=TEXT, role=TEXT, created=STAMP, expires=STAMP))
            ),
        )
    ),
)
READ_FILTERS["admin/payment-review"] = dict(
    page=VERSION,
    days=dict(VERSION, enum=[7, 30, 90]),
    status=dict(TEXT, enum=["all", "paid", "pending", "failed", "review", "cancelled"]),
)
NEW_OPERATIONS["admin/payment-review", "get"] = (
    "Contrôle des paiements Jèko",
    None,
    obj(
        dict(
            days=VERSION,
            page=VERSION,
            more=BOOL,
            updated=STAMP,
            totals=obj(
                {
                    name: NUMBER
                    for name in (
                        "paid",
                        "pending",
                        "failed",
                        "review",
                        "cancelled",
                        "gross",
                        "commission",
                        "transferred",
                        "refunded",
                    )
                }
            ),
            items=many(
                obj(
                    dict(
                        reference=TEXT,
                        created=STAMP,
                        amount=NUMBER,
                        method=TEXT,
                        status=TEXT,
                        reason=TEXT,
                    )
                )
            ),
        )
    ),
)
READ_FILTERS["public/subjects"] = dict(
    page=VERSION, area=TEXT, q=dict(TEXT, maxLength=80), grade=dict(TEXT, maxLength=20)
)
NEW_OPERATIONS["public/subjects", "get"] = (
    "Matières proposées par secteur hors données personnelles",
    None,
    obj(
        dict(
            items=many(obj(dict(subject=TEXT, multiple=BOOL))),
            more=BOOL,
            page=VERSION,
            areas=many(TEXT),
            updated=STAMP,
        )
    ),
)
PAYMENT_STATUS = dict(TEXT, enum=["pending", "failed", "review", "paid"])
NEW_SCHEMAS["PlanPayment"] = {
    "oneOf": [
        dict(
            obj(
                dict(
                    action=dict(TEXT, enum=["start"]),
                    amount=VERSION,
                    version=VERSION,
                    method=dict(
                        TEXT, enum=["wave", "orange", "mtn", "moov", "djamo", "jeko"]
                    ),
                )
            ),
            additionalProperties=False,
        ),
        dict(
            obj(dict(action=dict(TEXT, enum=["check"]), version=VERSION)),
            additionalProperties=False,
        ),
    ]
}
NEW_OPERATIONS["me/plans/{id}/payment", "post"] = (
    "Initier ou vérifier le paiement ponctuel du devis",
    "PlanPayment",
    obj(dict(status=PAYMENT_STATUS, redirect=TEXT, version=VERSION)),
)
NEW_OPERATIONS["me/plans", "get"] = (
    "Formules disponibles et historique",
    None,
    obj(
        dict(
            items=many(DOC),
            more=BOOL,
            methods=many(TEXT),
            history=many(
                obj(
                    dict(
                        id=UUID,
                        plan=UUID,
                        version=VERSION,
                        revision=VERSION,
                        name=TEXT,
                        state=TEXT,
                        expires=STAMP,
                        quote=NUMBER,
                        days=VERSION,
                        payment=TEXT,
                        open=BOOL,
                    )
                )
            ),
        )
    ),
)
READ_FILTERS["admin/subscriptions"] = dict(page=VERSION)
NEW_OPERATIONS["admin/subscriptions", "get"] = (
    "Abonnements payants et demandes à contrôler",
    None,
    obj(
        dict(
            stats=obj(
                dict(
                    active=NUMBER,
                    expiring=NUMBER,
                    revenue=NUMBER,
                    pending=NUMBER,
                    review=NUMBER,
                )
            ),
            page=VERSION,
            more=BOOL,
            updated=STAMP,
            items=many(
                obj(
                    dict(
                        id=UUID,
                        reference=TEXT,
                        status=PAYMENT_STATUS,
                        amount=NUMBER,
                        method=TEXT,
                        created=STAMP,
                        missing=BOOL,
                    )
                )
            ),
        )
    ),
)
NEW_SCHEMAS["SubscriptionCheck"] = obj(dict(requestId=UUID), optional=("requestId",))
NEW_OPERATIONS["admin/subscriptions/{id}/verify", "post"] = (
    "Relire la demande Jèko sans lancer de débit",
    "SubscriptionCheck",
    obj(dict(status=PAYMENT_STATUS, verified=BOOL)),
)
PERMISSIONS = obj(
    dict(
        version=VERSION,
        roles=many(TEXT),
        denied=many(TEXT),
        capabilities=many(obj(dict(key=TEXT, label=TEXT, role=TEXT))),
    )
)
NEW_SCHEMAS["StaffRights"] = obj(
    dict(
        version=VERSION,
        denied=dict(many(TEXT), uniqueItems=True),
        reason=dict(TEXT, minLength=10, maxLength=300),
    )
)
NEW_OPERATIONS["admin/accounts/{id}/permissions", "get"] = (
    "Actions autorisées et restrictions individuelles",
    None,
    PERMISSIONS,
)
NEW_OPERATIONS["admin/accounts/{id}/permissions", "post"] = (
    "Modifier les restrictions et fermer les sessions de l’agent",
    "StaffRights",
    PERMISSIONS,
)
for endpoint in ("admin/billing", "me/billing"):
    READ_FILTERS[endpoint] = dict(
        month=dict(TEXT, pattern="^20[0-9]{2}-(0[1-9]|1[0-2])$"),
        page=VERSION,
        kind=dict(TEXT, enum=["all", "receipt", "credit"]),
        export=dict(TEXT, enum=["csv", "pdf"]),
        number=dict(
            TEXT,
            pattern="^[RA]-[A-F0-9]{24}$",
            description="Requis uniquement pour un PDF.",
        ),
    )
    NEW_OPERATIONS[endpoint, "get"] = (
        "Justificatifs mensuels, PDF individuel et export CSV",
        None,
        obj(
            dict(
                month=TEXT,
                kind=TEXT,
                page=VERSION,
                more=BOOL,
                updated=STAMP,
                items=many(
                    obj(
                        dict(
                            number=TEXT,
                            kind=TEXT,
                            source=TEXT,
                            created=STAMP,
                            amount=NUMBER,
                            method=TEXT,
                            original=TEXT,
                        )
                    )
                ),
                totals=obj(
                    dict(
                        receipts=NUMBER,
                        credits=NUMBER,
                        net={"type": "integer"},
                        count=NUMBER,
                    )
                ),
                csv=TEXT,
                data=dict(TEXT, format="byte"),
            )
        ),
    )

RENEWAL_DETAILS = obj(
    dict(
        enabled=BOOL,
        eligible=BOOL,
        version=NUMBER,
        enrollment=dict(UUID, nullable=True),
        amount=NUMBER,
        days=NUMBER,
        name=TEXT,
        expires=dict(STAMP, nullable=True),
        reason=TEXT,
    )
)
NEW_SCHEMAS["RenewalChoice"] = {
    "oneOf": [
        dict(
            obj(
                dict(
                    enabled=dict(BOOL, enum=[True]),
                    version=NUMBER,
                    enrollment=UUID,
                    amount=NUMBER,
                    days=VERSION,
                )
            ),
            additionalProperties=False,
        ),
        dict(
            obj(dict(enabled=dict(BOOL, enum=[False]), version=NUMBER)),
            additionalProperties=False,
        ),
    ]
}
NEW_OPERATIONS["me/renewal", "get"] = (
    "Consentement au renouvellement",
    None,
    RENEWAL_DETAILS,
)
NEW_OPERATIONS["me/renewal", "post"] = (
    "Activer ou retirer le renouvellement sans prélèvement",
    "RenewalChoice",
    RENEWAL_DETAILS,
)
NEW_SCHEMAS["HourUse"] = obj(
    dict(enrollment=UUID, booking=UUID, version=VERSION, minutes=VERSION)
)
NEW_OPERATIONS["me/allowance", "get"] = (
    "Crédit horaire et séances éligibles",
    None,
    obj(
        dict(
            active=BOOL,
            enrollment=dict(UUID, nullable=True),
            total=NUMBER,
            used=NUMBER,
            remaining=NUMBER,
            expires=dict(STAMP, nullable=True),
            items=many(
                obj(
                    dict(
                        booking=UUID,
                        version=VERSION,
                        minutes=VERSION,
                        subject=TEXT,
                        start=STAMP,
                        learner=TEXT,
                        applied=BOOL,
                    )
                )
            ),
        )
    ),
)
NEW_OPERATIONS["me/allowance", "post"] = (
    "Imputer une séance terminée au forfait",
    "HourUse",
    obj(dict(used=NUMBER, remaining=NUMBER)),
)
REFUND_LINE = obj(
    dict(
        id=UUID,
        version=VERSION,
        created=STAMP,
        state=dict(TEXT, enum=["pending", "approved", "declined", "confirmed"]),
        amount=NUMBER,
        reason=TEXT,
        decision=TEXT,
        name=TEXT,
    )
)
REFUND_STATUS = obj(
    dict(
        amount=NUMBER,
        available=NUMBER,
        version=VERSION,
        fullOnly=BOOL,
        items=many(REFUND_LINE),
    )
)
NEW_SCHEMAS["PlanRefundRequest"] = obj(
    dict(amount=VERSION, reason=TEXT, version=VERSION)
)
NEW_SCHEMAS["PlanRefundDecision"] = obj(
    dict(action=dict(TEXT, enum=["approve", "decline"]), decision=TEXT, version=VERSION)
)
NEW_OPERATIONS["me/plans/{id}/refunds", "get"] = (
    "Solde et demandes de remboursement de la formule",
    None,
    REFUND_STATUS,
)
NEW_OPERATIONS["me/plans/{id}/refunds", "post"] = (
    "Demander un remboursement de formule",
    "PlanRefundRequest",
    REFUND_STATUS,
)
READ_FILTERS["me/plan-payments"] = dict(page=VERSION)
READ_FILTERS["admin/plan-refunds"] = dict(page=VERSION)
NEW_OPERATIONS["me/plan-payments", "get"] = (
    "Abonnements réglés",
    None,
    obj(
        dict(
            page=VERSION,
            more=BOOL,
            items=many(
                obj(dict(enrollment=UUID, name=TEXT, paid=STAMP, amount=NUMBER))
            ),
        )
    ),
)
FINANCE_AMOUNT = obj(dict(count=NUMBER, amount=NUMBER))
NEW_OPERATIONS["admin/finance-monitor", "get"] = (
    "Supervision financière Web en XOF et état des renouvellements",
    None,
    obj(
        dict(
            asOf=STAMP,
            worker=dict(TEXT, enum=["ok", "missing", "failed", "cache"]),
            failed=NUMBER,
            due=NUMBER,
            activePaid=NUMBER,
            planPending=FINANCE_AMOUNT,
            planApproved=FINANCE_AMOUNT,
            lessonPending=FINANCE_AMOUNT,
            payouts=FINANCE_AMOUNT,
            commission=NUMBER,
            paid=NUMBER,
        )
    ),
)
READ_FILTERS["admin/payouts"] = dict(page=VERSION)
NEW_OPERATIONS["admin/payouts", "get"] = (
    "Contrôler les soldes et commissions des séances sans ordre de transfert",
    None,
    obj(
        dict(
            page=VERSION,
            pages=VERSION,
            total=NUMBER,
            items=many(
                obj(
                    dict(
                        booking=UUID,
                        request=TEXT,
                        beneficiary=TEXT,
                        at=STAMP,
                        gross=NUMBER,
                        refunded=NUMBER,
                        paid=NUMBER,
                        pending=NUMBER,
                        commissionPaid=NUMBER,
                        remaining={"type": "integer"},
                        commission=dict(NUMBER, nullable=True),
                        net=dict(NUMBER, nullable=True),
                        rateBps=dict(NUMBER, maximum=9999, nullable=True),
                        status=TEXT,
                    )
                )
            ),
        )
    ),
)
NEW_OPERATIONS["admin/plan-refunds", "get"] = (
    "Demandes de remboursement des abonnements",
    None,
    obj(dict(page=VERSION, more=BOOL, items=many(REFUND_LINE))),
)
NEW_OPERATIONS["admin/plan-refunds/{id}/decision", "post"] = (
    "Statuer sur un remboursement sans ordre de virement",
    "PlanRefundDecision",
    obj(dict(state=TEXT)),
)
NEW_OPERATIONS["admin/plan-refunds/{id}/references", "get"] = (
    "Consulter les références après approbation",
    None,
    obj(
        dict(
            refund_id=UUID,
            request_id=UUID,
            beneficiary=UUID,
            amount=VERSION,
            currency=dict(TEXT, enum=["XOF"]),
        )
    ),
)
FISCAL_FIELDS = dict(
    number=dict(TEXT, pattern="^[RA]-[A-F0-9]{24}$"),
    amount=VERSION,
    reference=TEXT,
    url=TEXT,
)
FISCAL_LINK = obj(
    dict(
        **FISCAL_FIELDS,
        kind=TEXT,
        source=TEXT,
        original=TEXT,
        linked=BOOL,
        originalReference=TEXT
    )
)
NEW_SCHEMAS["FiscalAttachment"] = obj(
    dict(**FISCAL_FIELDS, month=MONTH, checked=dict(BOOL, enum=[True]))
)
for endpoint in ("me/fne", "admin/fne"):
    READ_FILTERS[endpoint] = dict(month=MONTH, number=FISCAL_FIELDS["number"])
    NEW_OPERATIONS[endpoint, "get"] = (
        "Vérifier le rattachement d’une pièce FNE",
        None,
        FISCAL_LINK,
    )
NEW_OPERATIONS["admin/fne", "post"] = (
    "Rattacher une pièce FNE après contrôle manuel",
    "FiscalAttachment",
    FISCAL_LINK,
)

from . import (
    withdrawal_contract,
    extension_contract,
    incident_contract,
    curriculum_contract,
    cost_contract,
    study_contract,
    goal_contract,
    invite_contract,
    template_contract,
    advisor_contract,
    quality_contract,
    demand_contract,
    optout_contract,
    verification_contract,
    progress_contract,
    target_contract,
    map_contract,
    home_location_contract,
    records_contract,
    duplicate_contract,
    history_contract,
    reply_contract,
    support_contract,
    learning_contract,
    tutor_link_contract,
)

for extension in (
    withdrawal_contract,
    extension_contract,
    incident_contract,
    curriculum_contract,
    cost_contract,
    study_contract,
    goal_contract,
    invite_contract,
    template_contract,
    advisor_contract,
    quality_contract,
    demand_contract,
    optout_contract,
    verification_contract,
    progress_contract,
    target_contract,
    map_contract,
    home_location_contract,
    records_contract,
    duplicate_contract,
    history_contract,
    reply_contract,
    support_contract,
    learning_contract,
    tutor_link_contract,
):
    extension.register(NEW_OPERATIONS, NEW_SCHEMAS, READ_FILTERS)

OPERATIONS.update(NEW_OPERATIONS)


NEW_SCHEMAS["RetryInbox"] = obj(dict(confirm=dict(BOOL, enum=[True])))


def enrich(schema: dict) -> dict:
    schema["security"] = [{"CookieSession": []}, {"MobileBearer": []}]
    schema["components"] = {
        "securitySchemes": {
            "CookieSession": {"type": "apiKey", "in": "cookie", "name": "minprof"},
            "MobileBearer": {"type": "http", "scheme": "bearer"},
        },
        "schemas": schemas() | NEW_SCHEMAS,
    }
    for path, methods in schema["paths"].items():
        route = path.removeprefix("/api/v1/")
        for method, op in methods.items():
            if route in (
                "public/tutor",
                "public/subjects",
                "public/contact",
                "public/cms",
                "auth/demo",
                "auth/challenges",
                "auth/verify",
            ):
                op["security"] = []
            op["parameters"].append(
                {
                    "in": "header",
                    "name": "X-Minprof",
                    "required": True,
                    "schema": dict(TEXT, enum=["1"]),
                }
            )
            if route == "locations":
                op["parameters"].append(
                    {
                        "in": "query",
                        "name": "q",
                        "required": True,
                        "schema": dict(TEXT, minLength=2, maxLength=80),
                    }
                )
            if route in ("searches/{id}/slots", "searches/{id}/profile"):
                op["parameters"].append(
                    {"in": "query", "name": "offer", "required": True, "schema": UUID}
                )
            for key, kind in ADMIN_FILTERS.get(route, {}).items():
                op["parameters"].append({"in": "query", "name": key, "schema": kind})
            if method == "get":
                for key, kind in READ_FILTERS.get(route, {}).items():
                    op["parameters"].append(
                        {
                            "in": "query",
                            "name": key,
                            "schema": kind,
                            **(
                                {"required": True}
                                if route in ("me/fne", "admin/fne", "public/tutor")
                                else {}
                            ),
                        }
                    )
            if method == "put" and route == "me/budget":
                op["parameters"].append(
                    {"in": "query", "name": "month", "schema": MONTH, "required": True}
                )
            if route == "admin/audit":
                for key, kind in (
                    ("date", dict(TEXT, format="date")),
                    ("operation", TEXT),
                    ("agent", UUID),
                ):
                    op["parameters"].append(
                        {"in": "query", "name": key, "schema": kind}
                    )
            if (route, method) not in OPERATIONS:
                continue
            summary, body, output = OPERATIONS[route, method]
            op["summary"] = summary
            if body:
                op["requestBody"] = {"required": True, "content": content(ref(body))}
            if body and route.startswith("bookings"):
                op["parameters"].append(
                    {
                        "in": "header",
                        "name": "Idempotency-Key",
                        "required": body != "BookingAction",
                        "schema": dict(TEXT, minLength=1, maxLength=100),
                        "description": "Obligatoire sauf pour pin. Réutiliser la même clé pour rejouer la même commande.",
                    }
                )
            op["responses"]["200"].update(
                content=content(output),
                headers={"Cache-Control": {"schema": dict(TEXT, enum=["no-store"])}},
            )
            for status, description in ERRORS.items():
                error = ref("Error")
                if body == "BookingAction" and status == 422:
                    error = {"oneOf": [error, ref("InvalidCode")]}
                op["responses"][str(status)] = {
                    "description": description,
                    "content": content(error),
                }
    return schema
