def register(ops, schemas, filters):
    from .contract import BOOL, NUMBER, TEXT, STAMP, many, obj
    from .demand_report import ROOT, PERIODS, COLUMNS

    fields = dict.fromkeys(COLUMNS, NUMBER)
    filters[ROOT] = dict(
        weeks=dict(TEXT, enum=list(PERIODS)),
        subject=TEXT,
        export=dict(TEXT, enum=["csv"]),
    )
    ops[ROOT, "get"] = (
        "Demandes reçues et projection empirique pour la semaine en cours",
        None,
        obj(
            dict(
                asOf=STAMP,
                weeks=NUMBER,
                subjects=many(TEXT),
                csv=TEXT,
                totals=obj(fields),
                prediction=dict(
                    obj(dict(low=NUMBER, estimate=NUMBER, high=NUMBER)), nullable=True
                ),
                items=many(
                    obj(dict(week=dict(TEXT, format="date"), complete=BOOL, **fields))
                ),
            ),
            optional=("csv",),
        ),
    )
