def register(ops, schemas, filters):
    from .contract import NUMBER, BOOL, TEXT, obj, many
    from .advisor import TASKS

    role = dict(TEXT, enum=list(TASKS))
    fields = obj(dict(key=TEXT, label=TEXT, choices=many(TEXT)))
    task = obj(dict(key=TEXT, label=TEXT, fields=many(TEXT)))
    catalog = obj(
        dict(
            role=role,
            configured=BOOL,
            enabled=BOOL,
            tasks=many(task),
            fields=many(fields),
        )
    )
    settings = dict(role=role, enabled=BOOL, version=NUMBER)
    usage = obj(dict(**settings, calls=NUMBER, failures=NUMBER, tokens=NUMBER))
    overview = obj(dict(configured=BOOL, days=NUMBER, roles=many(usage)))
    schemas["AdvisorToggle"] = dict(obj(settings), additionalProperties=False)
    schemas["AdvisorRequest"] = dict(
        obj(
            dict(
                task=dict(
                    TEXT,
                    enum=sorted({key for tasks in TASKS.values() for key in tasks}),
                ),
                answers={
                    "type": "object",
                    "additionalProperties": TEXT,
                    "description": "Choix du catalogue autorisés par la tâche et le rôle.",
                },
            )
        ),
        additionalProperties=False,
    )
    ops["me/advisor", "get"] = (
        "Tâches et choix disponibles pour le rôle courant",
        None,
        catalog,
    )
    ops["me/advisor", "post"] = (
        "Proposer un brouillon sans le publier",
        "AdvisorRequest",
        obj(dict(draft=dict(TEXT, minLength=1, maxLength=2400))),
    )
    ops["admin/advisor", "get"] = (
        "État de l’assistant et usage agrégé sur 30 jours",
        None,
        overview,
    )
    ops["admin/advisor", "post"] = (
        "Gérer l’activation d’un rôle",
        "AdvisorToggle",
        overview,
    )
