"""Documentation des réponses publiques et de la file de relecture."""


def register(ops, schemas, filters):
    from .contract import BOOL, STAMP, TEXT, UUID, VERSION, many, obj
    from .review_replies import REASONS

    row = obj(
        dict(
            id=UUID,
            version=VERSION,
            at=STAMP,
            subject=TEXT,
            rating=dict(VERSION, maximum=5),
            review=TEXT,
            state=dict(TEXT, enum=["none", "pending", "declined", "published"]),
            text=TEXT,
            reason=TEXT,
        )
    )
    for route, title in (
        ("me/verified-reviews", "Mes avis sur les séances terminées"),
        ("admin/review-replies", "Réponses à modérer par l’assistance affectée"),
    ):
        filters[route] = dict(page=VERSION)
        ops[route, "get"] = (
            title,
            None,
            obj(dict(items=many(row), more=BOOL, page=VERSION)),
        )
    schemas["ReviewReply"] = dict(
        obj(dict(version=VERSION, text=dict(TEXT, minLength=1, maxLength=400))),
        additionalProperties=False,
    )
    schemas["ReplyDecision"] = {
        "oneOf": [
            dict(
                obj(
                    dict(
                        version=VERSION,
                        publish=dict(BOOL, enum=[flag]),
                        reason=dict(TEXT, enum=values),
                    )
                ),
                additionalProperties=False,
            )
            for flag, values in ((True, [""]), (False, list(REASONS)))
        ]
    }
    ops["reviews/{id}/reply", "post"] = (
        "Soumettre une réponse à un avis",
        "ReviewReply",
        obj(dict(state=dict(TEXT, enum=["pending"]))),
    )
    ops["admin/review-replies/{id}", "post"] = (
        "Décider de la publication",
        "ReplyDecision",
        obj(dict(state=dict(TEXT, enum=["published", "declined"]))),
    )
