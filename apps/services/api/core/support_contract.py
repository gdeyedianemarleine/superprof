"""Contrat public de la supervision des tickets."""


def register(ops, schemas, filters):
    from .contract import BOOL, NUMBER, STAMP, TEXT, UUID, VERSION, many, obj
    from .support_monitor import FILTERS, REASONS, ROOT

    agents = ROOT + "/{id}/agents"
    assignment = ROOT + "/{id}/reassign"
    filters[ROOT] = dict(page=VERSION, queue=dict(TEXT, enum=list(FILTERS)))
    filters[agents] = dict(page=VERSION)
    page = dict(page=VERSION, pages=VERSION)
    ops[ROOT, "get"] = (
        "Suivi des délais des dossiers d’assistance",
        None,
        obj(
            dict(
                **page,
                asOf=STAMP,
                counts=obj({k: NUMBER for k in FILTERS}),
                items=many(
                    obj(
                        dict(
                            id=UUID,
                            version=VERSION,
                            created=STAMP,
                            priority=BOOL,
                            state=TEXT,
                            kind=TEXT,
                            agent=TEXT,
                        )
                    )
                )
            )
        ),
    )
    ops[agents, "get"] = (
        "Agents habilités hors participants, par charge",
        None,
        obj(
            dict(
                **page,
                version=VERSION,
                items=many(obj(dict(id=UUID, code=TEXT, workload=NUMBER)))
            )
        ),
    )
    schemas["SupportAssignment"] = dict(
        obj(dict(agent=UUID, version=VERSION, reason=dict(TEXT, enum=list(REASONS)))),
        additionalProperties=False,
    )
    ops[assignment, "post"] = (
        "Affecter le ticket à une autre personne habilitée",
        "SupportAssignment",
        obj(dict(version=VERSION)),
    )
