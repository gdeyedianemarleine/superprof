"""Schémas de l'historique des reversements."""


def register(ops, schemas, filters):
    from .contract import BOOL, NUMBER, STAMP, TEXT, VERSION, many, obj, ref

    calendar = dict(TEXT, format="date")
    period = dict(TEXT, enum=["day", "week", "month", "year"])
    number = dict(TEXT, pattern="^V-[0-9A-F]{32}$")
    fields = dict(gross=NUMBER, commission=NUMBER, paid=NUMBER)
    schemas["PayoutHistory"] = obj(
        dict(
            start=calendar,
            end=calendar,
            period=period,
            currency=dict(TEXT, enum=["XOF"]),
            page=VERSION,
            more=BOOL,
            totals=obj(dict(count=NUMBER, **fields)),
            items=many(
                obj(
                    dict(
                        number=number,
                        created=STAMP,
                        lesson=STAMP,
                        travel=dict(NUMBER, nullable=True),
                        **fields
                    )
                )
            ),
        )
    )
    for path in ["me/payout-history", "admin/payout-history"]:
        filters[path] = dict(
            date=calendar,
            period=period,
            page=dict(VERSION, maximum=9999999),
            export=dict(TEXT, enum=["csv", "pdf"]),
            number=number,
        )
        ops[path, "get"] = (
            "Reversements par date d’enregistrement à Abidjan. CSV du filtre entier ou PDF par référence.",
            None,
            dict(
                oneOf=[
                    ref("PayoutHistory"),
                    obj(dict(csv=TEXT)),
                    obj(dict(data=dict(TEXT, format="byte"))),
                ]
            ),
        )
