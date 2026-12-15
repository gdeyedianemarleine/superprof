def register(ops, schemas, filters):
    from .contract import BOOL, MONTH, NUMBER, TEXT, STAMP, UUID, VERSION, many, obj
    from .study_goals import EXAMS, LEVELS, ROOT

    fields = dict(
        objective=dict(TEXT, maxLength=140, minLength=1),
        skill=dict(TEXT, maxLength=140, minLength=1),
        chapter=dict(TEXT, maxLength=140, minLength=1),
        exam=dict(TEXT, enum=list(EXAMS)),
        level=dict(TEXT, enum=list(LEVELS)),
    )
    item = obj(
        dict(
            lesson=UUID,
            at=STAMP,
            learner=TEXT,
            tutor=TEXT,
            subject=TEXT,
            version=NUMBER,
            shared=BOOL,
            canExport=BOOL,
            exportAllowed=BOOL,
            extra=TEXT,
            fields=dict(obj(fields), nullable=True),
        )
    )
    filters[ROOT] = dict(page=VERSION, month=MONTH)
    ops[ROOT, "get"] = (
        "Objectifs par mois, élève, matière et répétiteur",
        None,
        obj(
            dict(
                page=VERSION,
                pages=VERSION,
                month=MONTH,
                months=many(MONTH),
                editable=BOOL,
                items=many(item),
            )
        ),
    )

    def intent(actions, **payload):
        return dict(
            obj(
                dict(
                    action=dict(TEXT, enum=actions),
                    month=MONTH,
                    version=NUMBER,
                    **payload
                )
            ),
            additionalProperties=False,
        )

    schemas["StudyCommand"] = {
        "oneOf": [
            intent(["share"], allowExport=BOOL),
            intent(["update"], **fields),
            intent(["revoke", "ask", "withdraw", "accept", "decline", "export"]),
        ]
    }
    ops[ROOT + "/{id}", "post"] = (
        "Gérer le partage mensuel, le bilan et la demande de cours",
        "StudyCommand",
        {"oneOf": [obj(dict(version=VERSION)), obj(dict(csv=TEXT))]},
    )
