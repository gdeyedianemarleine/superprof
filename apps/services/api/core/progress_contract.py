def register(ops, schemas, filters):
    from .contract import LEVEL, MONTH, NUMBER, STAMP, TEXT, UUID, VERSION, many, obj

    person = obj(
        dict(
            lesson=UUID,
            learner_ref=dict(TEXT, pattern="^[a-f0-9]{64}$"),
            nickname=TEXT,
            grade=TEXT,
            subject=TEXT,
            state=TEXT,
            start=STAMP,
        )
    )
    entry = obj(
        dict(
            start=STAMP,
            autonomy=LEVEL,
            followup=dict(LEVEL, nullable=True, enum=[*LEVEL["enum"], None]),
            strengths=TEXT,
            difficulties=TEXT,
            nextStep=TEXT,
        )
    )
    subject = obj(
        dict(
            title=TEXT,
            sessions=NUMBER,
            minutes=NUMBER,
            observations=many(entry),
            average=dict(type="number", nullable=True),
            change=dict(type="number", nullable=True),
            scores=NUMBER,
        )
    )
    root = "me/learner-progress"
    item = root + "/{id}"
    filters[root] = dict(page=VERSION)
    filters[item] = dict(month=MONTH)
    ops[root, "get"] = (
        "Élèves attribués au répétiteur par référence privée",
        None,
        obj(dict(page=VERSION, pages=VERSION, items=many(person))),
    )
    ops[item, "get"] = (
        "Bilan mensuel privé des séances du répétiteur",
        None,
        obj(
            dict(
                learner=person,
                objective=TEXT,
                month=MONTH,
                months=many(MONTH),
                subjects=many(subject),
            )
        ),
    )
