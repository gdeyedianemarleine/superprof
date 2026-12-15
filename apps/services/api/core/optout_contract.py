def register(ops, schemas, filters):
    from .contract import BOOL, UUID, NUMBER, STAMP, many, obj

    admin = "admin/marketing-optouts"
    schemas["OptoutRequest"] = obj(dict(version=UUID))
    schemas["OptoutCheck"] = obj(dict(request=UUID))
    ops["me/marketing-optout-request", "post"] = (
        "Se désabonner et solliciter une vérification",
        "OptoutRequest",
        obj(dict(granted=BOOL)),
    )
    ops[admin, "get"] = (
        "Consentements agrégés et demandes anonymisées",
        None,
        obj(
            dict(
                subscribed=NUMBER,
                newsletter=NUMBER,
                announcement=NUMBER,
                pending=NUMBER,
                items=many(obj(dict(id=UUID, created=STAMP))),
            )
        ),
    )
    ops[admin, "post"] = (
        "Vérifier et clôturer un désabonnement demandé",
        "OptoutCheck",
        obj(dict(handled=BOOL)),
    )
