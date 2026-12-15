def register(ops, schemas, filters):
    from .contract import BOOL, MONTH, NUMBER, VERSION, many, obj

    def group(*keys):
        return dict(obj({key: NUMBER for key in keys}), nullable=True)

    route = "admin/learning-monitor"
    filters[route] = dict(month=MONTH)
    ops[route, "get"] = (
        "Statistiques pédagogiques mensuelles avec protection des petits effectifs",
        None,
        obj(
            dict(
                month=MONTH,
                months=many(MONTH),
                minimum=VERSION,
                progressReady=BOOL,
                records=group("reports", "learners", "families"),
                diagnostics=group("independent", "guided", "retry", "unobserved"),
                progress=group("higher", "stable", "lower", "unpaired"),
            )
        ),
    )
