def register(ops, schemas, filters):
    from .contract import VERSION, UUID, TEXT, BOOL, STAMP, obj, many
    from .incidents import ADMIN, MINE, COURSES, OPERATIONS, CATEGORIES

    category = dict(TEXT, enum=list(CATEGORIES))
    base = dict(
        id=UUID,
        course=STAMP,
        created=STAMP,
        version=VERSION,
        category=category,
        state=TEXT,
    )
    for route in (ADMIN, MINE, COURSES):
        filters[route] = dict(page=VERSION)
        row = base
        if route == ADMIN:
            filters[route]["queue"] = dict(TEXT, enum=["open", "closed"])
            row = dict(**base, mine=BOOL, claimable=BOOL, mayWarn=BOOL, warned=BOOL)
        elif route == COURSES:
            row = dict(id=UUID, start=STAMP, subject=TEXT)
        ops[route, "get"] = (
            "Suivi des signalements de sécurité",
            None,
            obj(dict(page=VERSION, pages=VERSION, items=many(obj(row)))),
        )
    schemas["CourseIncident"] = obj(
        dict(
            booking=UUID,
            category=category,
            detail=dict(TEXT, minLength=1, maxLength=1800),
        )
    )
    schemas["IncidentAction"] = obj(
        dict(version=VERSION, action=dict(TEXT, enum=list(OPERATIONS)))
    )
    ops[MINE, "post"] = (
        "Signaler un incident confidentiel",
        "CourseIncident",
        obj(base),
    )
    ops[ADMIN + "/{id}/action", "post"] = (
        "Traiter un incident confidentiel",
        "IncidentAction",
        obj(dict(version=VERSION, detail=TEXT)),
    )
