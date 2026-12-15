def register(ops, schemas, filters):
    from .contract import TEXT, VERSION, NUMBER, many, obj

    route = "admin/quality-insights"
    filters[route] = dict(months=dict(VERSION, enum=[3, 6, 12], default=6))
    ops[route, "get"] = (
        "Tendances mensuelles des notes vérifiées et des observations pédagogiques",
        None,
        obj(
            dict(
                minimum=VERSION,
                items=many(
                    obj(
                        dict(
                            month=TEXT,
                            reviews=dict(
                                obj(dict(high=NUMBER, other=NUMBER)), nullable=True
                            ),
                            reports=dict(
                                obj(
                                    dict(
                                        independent=NUMBER,
                                        guided=NUMBER,
                                        retry=NUMBER,
                                        unknown=NUMBER,
                                    )
                                ),
                                nullable=True,
                            ),
                        )
                    )
                ),
            )
        ),
    )
