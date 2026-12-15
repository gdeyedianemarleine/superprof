def register(ops, schemas, filters):
    from .contract import TEXT, obj
    from .extensions import DURATIONS, ACTIONS

    path = "bookings/{id}/extension"
    version = {"type": "integer", "minimum": 0}
    reply = obj(
        dict(
            version=version,
            state=dict(TEXT, enum=["none", *[item[1] for item in ACTIONS.values()]]),
            minutes={"type": "integer", "enum": [0, *DURATIONS]},
        )
    )
    schemas["ExtendLesson"] = {
        "oneOf": [
            obj(
                dict(
                    action=dict(TEXT, enum=["propose"]),
                    version=version,
                    minutes={"type": "integer", "enum": list(DURATIONS)},
                )
            ),
            obj(
                dict(
                    action=dict(TEXT, enum=["accept", "decline", "withdraw"]),
                    version=version,
                )
            ),
        ]
    }
    ops[path, "get"] = ("Consulter la prolongation d’une séance en cours", None, reply)
    ops[path, "post"] = (
        "Proposer ou traiter une prolongation gratuite",
        "ExtendLesson",
        reply,
    )
