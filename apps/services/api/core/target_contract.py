def register(ops, schemas, filters):
    from .contract import BOOL, STAMP, MONTH, NUMBER, many, obj
    from .finance_targets import ROOT, MAX

    year = dict(NUMBER, minimum=2000, maximum=2099)
    amount = dict(NUMBER, maximum=MAX)
    fields = dict(month=MONTH, amount=amount, version=NUMBER)
    schemas["CommissionTarget"] = obj(fields)
    summary = obj(
        dict(
            year=year,
            asOf=STAMP,
            earned=NUMBER,
            planned=NUMBER,
            items=many(
                obj(
                    dict(
                        **fields,
                        updated=dict(STAMP, nullable=True),
                        earned=NUMBER,
                        count=NUMBER,
                        delta=dict(type="integer", nullable=True),
                        editable=BOOL,
                    )
                )
            ),
        )
    )
    filters[ROOT] = dict(year=year)
    ops[ROOT, "get"] = (
        "Budget annuel et écarts des commissions confirmées",
        None,
        summary,
    )
    ops[ROOT, "post"] = (
        "Fixer ou désactiver un objectif mensuel de commissions",
        "CommissionTarget",
        summary,
    )
