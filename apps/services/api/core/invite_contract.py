def register(ops, schemas, filters):
    from .contract import TEXT, UUID, BOOL, VERSION, STAMP, many, obj
    from .tutor_invites import ADMIN, MINE, KINDS, LANGUAGES

    base = dict(id=UUID, version=VERSION, state=TEXT)
    kind = dict(TEXT, enum=list(KINDS))
    language = dict(TEXT, enum=list(LANGUAGES))
    for route in (ADMIN, MINE):
        filters[route] = dict(page=VERSION)
        ops[route, "get"] = (
            "Invitations à la candidature ou à sa mise à jour",
            None,
            obj(
                dict(
                    page=VERSION,
                    pages=VERSION,
                    languages=many(language),
                    items=many(
                        obj(
                            dict(
                                **base,
                                kind=kind,
                                language=language,
                                expires=STAMP,
                                account=TEXT
                            )
                        )
                    ),
                )
            ),
        )
    schemas["TutorInvitation"] = obj(
        dict(
            kind=kind,
            language=language,
            reference=dict(TEXT, pattern="^[0-9A-Fa-f]{8,32}$"),
        )
    )
    schemas["TutorAcceptance"] = obj(dict(accept=BOOL, version=VERSION))
    schemas["TutorRevocation"] = obj(dict(version=VERSION))
    ops[ADMIN, "post"] = (
        "Proposer une candidature sans approbation",
        "TutorInvitation",
        obj(base),
    )
    ops[ADMIN + "/{id}/cancel", "post"] = (
        "Retirer la proposition",
        "TutorRevocation",
        obj(base),
    )
    ops[MINE + "/{id}/reply", "post"] = (
        "Accepter ou refuser la proposition",
        "TutorAcceptance",
        obj(base),
    )
