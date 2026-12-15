def register(ops, schemas, filters):
    from .contract import BOOL, STAMP, TEXT, UUID, NUMBER, VERSION, obj, many
    from .withdrawals import STATES

    schemas["WithdrawalRequest"] = obj(
        dict(booking=UUID, amount=VERSION, version=VERSION)
    )
    schemas["WithdrawalDecision"] = obj(
        dict(approve=BOOL, reason=dict(TEXT, maxLength=300), version=VERSION)
    )
    schemas["WithdrawalCancel"] = obj(dict(version=VERSION))
    for path, states in (
        ("me/withdrawals", ("available", *STATES)),
        ("admin/withdrawals", STATES),
    ):
        state = dict(TEXT, enum=list(states))
        filters[path] = dict(page=VERSION, state=state)
        item = obj(
            dict(
                id=dict(UUID, nullable=True),
                booking=UUID,
                state=state,
                version=VERSION,
                at=STAMP,
                gross=NUMBER,
                amount=dict(NUMBER, nullable=True),
                commission=dict(NUMBER, nullable=True),
                reason=TEXT,
                block=TEXT,
                created=dict(STAMP, nullable=True),
                decided=dict(STAMP, nullable=True),
                confirmed=dict(STAMP, nullable=True),
            )
        )
        ops[path, "get"] = (
            "Retraits du répétiteur par statut",
            None,
            obj(dict(page=VERSION, pages=VERSION, total=NUMBER, items=many(item))),
        )
    result = obj(dict(id=UUID, state=dict(TEXT, enum=list(STATES))))
    ops["me/withdrawals", "post"] = (
        "Demander le retrait du net d’une séance",
        "WithdrawalRequest",
        result,
    )
    ops["me/withdrawals/{id}/cancel", "post"] = (
        "Annuler une demande en attente",
        "WithdrawalCancel",
        result,
    )
    ops["admin/withdrawals/{id}/decision", "post"] = (
        "Statuer sur une demande sans ordre de virement",
        "WithdrawalDecision",
        result,
    )
