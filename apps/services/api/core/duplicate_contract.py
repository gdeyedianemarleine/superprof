def register(ops, schemas, filters):
    from .contract import STAMP, BOOL, TEXT, UUID, NUMBER, VERSION, obj, many

    root = "admin/duplicate-monitor"
    states = ["open", "escalated", "distinct"]
    status = dict(TEXT, enum=states)
    days = dict(NUMBER, enum=[7, 30, 90])
    filters[root] = dict(
        page=VERSION, days=days, status=dict(TEXT, enum=["all", *states])
    )
    payment = obj(
        dict(
            issued=STAMP,
            kind=dict(TEXT, enum=["subscription", "lesson"]),
            amount=VERSION,
            number=TEXT,
        )
    )
    case = obj(
        dict(
            id=UUID,
            reason=dict(TEXT, enum=["reference", "close"]),
            status=status,
            version=NUMBER,
            payments=dict(many(payment), minItems=2, maxItems=2),
        )
    )
    ops[root, "get"] = (
        "Doubles paiements potentiels sur les encaissements rapprochés de la période",
        None,
        obj(
            dict(
                page=VERSION,
                days=days,
                updated=STAMP,
                more=BOOL,
                totals=obj(dict.fromkeys(states, NUMBER)),
                items=many(case),
            )
        ),
    )
    schemas["DuplicateDecision"] = dict(
        obj(dict(version=NUMBER, decision=status, days=days)),
        additionalProperties=False,
    )
    ops[root + "/{id}", "post"] = (
        "Journaliser une qualification sans modifier les paiements",
        "DuplicateDecision",
        obj(dict(version=VERSION, status=status)),
    )
