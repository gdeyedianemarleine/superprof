def register(ops, schemas, filters):
    from .contract import MONTH, VERSION, NUMBER, TEXT, UUID, BOOL, STAMP, many, obj
    from .cost_ledger import ROOT, REFERENCE
    from .cost_models import KINDS, REASONS, MAX_COST

    amount = dict(NUMBER, maximum=MAX_COST)
    signed = dict(type="integer", nullable=True)
    day = dict(TEXT, format="date")
    row = dict(
        day=day,
        reference=dict(TEXT, pattern="^" + REFERENCE + "$"),
        kind=dict(TEXT, enum=list(KINDS)),
        amount=dict(amount, minimum=1),
    )
    item = obj(
        dict(
            **row,
            id=UUID,
            version=VERSION,
            created=STAMP,
            voided=dict(STAMP, nullable=True),
            reason=dict(TEXT, enum=["", *REASONS])
        )
    )
    report = obj(
        dict(
            month=MONTH,
            page=VERSION,
            more=BOOL,
            today=day,
            currency=dict(TEXT, enum=["XOF"]),
            earned=NUMBER,
            spent=NUMBER,
            net=signed,
            target=dict(NUMBER, nullable=True),
            planned=dict(NUMBER, nullable=True),
            projected=signed,
            version=NUMBER,
            totals=obj(dict(count=NUMBER, **dict.fromkeys(KINDS, NUMBER))),
            items=many(item),
        )
    )

    def variant(action, **fields):
        return dict(
            obj(dict(action=dict(TEXT, enum=[action]), month=MONTH, **fields)),
            additionalProperties=False,
        )

    schemas["CostOperation"] = dict(
        oneOf=[
            variant("add", **row),
            variant(
                "void", version=VERSION, id=UUID, reason=dict(TEXT, enum=list(REASONS))
            ),
            variant("project", version=NUMBER, amount=amount),
        ]
    )
    filters[ROOT] = dict(month=MONTH, page=VERSION, export=dict(TEXT, enum=["csv"]))
    ops[ROOT, "get"] = (
        "Journal de gestion mensuel en XOF, prévisions et CSV",
        None,
        dict(oneOf=[report, obj(dict(csv=TEXT))]),
    )
    ops[ROOT, "post"] = (
        "Saisir ou annuler une dépense et renseigner les prévisions",
        "CostOperation",
        report,
    )
