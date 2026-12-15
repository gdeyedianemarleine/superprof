def register(ops, schemas, filters):
    from .contract import TEXT, BOOL, UUID, STAMP, NUMBER, VERSION, many, obj
    from .verification_monitor import MINE, ADMIN, CAUSES

    optional = dict(STAMP, nullable=True)
    schemas["VerificationAssignment"] = obj(
        dict(reviewer=UUID, version=VERSION, cause=dict(TEXT, enum=list(CAUSES)))
    )
    ops[MINE, "get"] = (
        "Suivi personnel de la candidature",
        None,
        obj(
            dict(
                state=dict(TEXT, enum=["draft", "pending", "approved", "rejected"]),
                assigned=BOOL,
                reason=TEXT,
                submitted=optional,
                decided=optional,
                documents=many(obj(dict(kind=TEXT, created=STAMP))),
            )
        ),
    )
    filters[ADMIN] = dict(page=VERSION, unassigned=dict(TEXT, enum=["0", "1"]))
    ops[ADMIN, "get"] = (
        "Dossiers à vérifier et répartition de charge",
        None,
        obj(
            dict(
                page=VERSION,
                pages=VERSION,
                total=NUMBER,
                causes=many(TEXT),
                staff=many(obj(dict(id=UUID, label=TEXT, load=NUMBER))),
                items=many(
                    obj(
                        dict(
                            id=UUID,
                            label=TEXT,
                            version=VERSION,
                            reviewer=dict(UUID, nullable=True),
                            identity=BOOL,
                            diploma=BOOL,
                            submitted=optional,
                        )
                    )
                ),
            )
        ),
    )
    ops[ADMIN + "/{id}/assign", "post"] = (
        "Confier un dossier à un vérificateur habilité",
        "VerificationAssignment",
        obj(dict(version=VERSION)),
    )
