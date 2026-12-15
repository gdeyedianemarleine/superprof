def register(ops, schemas, filters):
    from .contract import TEXT, UUID, STAMP, BOOL, VERSION, NUMBER, many, obj
    from .curriculum import ADMIN, PUBLIC, KINDS, LIMITS

    kind = dict(TEXT, enum=list(KINDS))
    year = dict(TEXT, pattern="^[0-9]{4}-[0-9]{4}$")
    details = obj(
        dict(
            **{k: dict(TEXT, maxLength=n) for k, n in LIMITS.items()},
            partner=BOOL,
            documentDate=dict(TEXT, format="date"),
            examDate=TEXT
        )
    )
    fields = dict(
        kind=kind,
        year=year,
        title=dict(TEXT, maxLength=120),
        published=BOOL,
        checked=BOOL,
        details=details,
    )
    response = obj(
        dict(**fields, id=UUID, version=VERSION, created=STAMP, agreementOnFile=BOOL),
        optional=("agreementOnFile",),
    )
    write = obj(dict(**fields, version=NUMBER, agreement=dict(TEXT, maxLength=80)))
    schemas["CurriculumDraft"] = write
    schemas["CurriculumEdit"] = {
        "oneOf": [write, obj(dict(version=VERSION, withdraw=dict(BOOL, enum=[True])))]
    }
    for route in (ADMIN, PUBLIC, ADMIN + "/{id}"):
        filters[route] = dict(page=VERSION)
        if not route.endswith("}"):
            filters[route].update(year=year, q=dict(TEXT, maxLength=80), kind=kind)
        ops[route, "get"] = (
            "Consulter les fiches du référentiel pédagogique",
            None,
            obj(
                dict(
                    page=VERSION,
                    pages=VERSION,
                    subjects=many(TEXT),
                    items=many(response),
                )
            ),
        )
    ops[ADMIN, "post"] = ("Ajouter une fiche documentée", "CurriculumDraft", response)
    ops[ADMIN + "/{id}", "post"] = (
        "Réviser ou retirer une fiche documentée",
        "CurriculumEdit",
        response,
    )
