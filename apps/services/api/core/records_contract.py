def register(ops, schemas, filters):
    from .account_records import ROOT, DIPLOMA, REASONS, ROLES, SECTIONS
    from .contract import TEXT, UUID, BOOL, STAMP, NUMBER, VERSION, many, obj

    role = dict(TEXT, enum=list(ROLES))
    page = dict(page=VERSION, pages=VERSION, total=NUMBER)
    summary = dict(active=BOOL, created=STAMP)
    filters[ROOT] = dict(
        role=role, page=VERSION, q=dict(TEXT, minLength=4, maxLength=36)
    )
    ops[ROOT, "get"] = (
        "Recherche administrative par référence",
        None,
        obj(dict(**page, items=many(obj(dict(id=UUID, **summary))))),
    )
    schemas["OpenAccountRecord"] = dict(
        obj(
            dict(
                role=role,
                section=dict(TEXT, enum=list(SECTIONS)),
                reason=dict(TEXT, enum=list(REASONS)),
                page=VERSION,
            )
        ),
        additionalProperties=False,
    )
    profile = dict(
        bookings=NUMBER,
        completed=NUMBER,
        emailVerified=BOOL,
        validation=TEXT,
        children=NUMBER,
        offers=many(obj(dict(subject=TEXT, grade=TEXT, hourly=NUMBER))),
    )
    sections = [
        dict(**profile, smsVerified=BOOL),
        dict(
            **profile,
            diploma=dict(TEXT, enum=list(DIPLOMA)),
            weeklyDays=dict(NUMBER, minimum=0, maximum=7),
            weeklyMinutes=dict(NUMBER, minimum=0, maximum=10080),
            communes=many(TEXT),
            minimumTeachers=VERSION,
        ),
        dict(services=many(obj(dict(start=STAMP, subject=TEXT, state=TEXT)))),
        dict(changes=many(obj(dict(at=STAMP, label=TEXT)))),
    ]
    ops[ROOT + "/{id}/open", "post"] = (
        "Consultation motivée d’un dossier administratif",
        "OpenAccountRecord",
        {"oneOf": [obj(dict(**page, **summary, **section)) for section in sections]},
    )
