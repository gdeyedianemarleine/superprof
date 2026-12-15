def register(ops, schemas, filters):
    from .contract import obj, many, TEXT, UUID, NUMBER, BOOL

    position = {"type": "number"}
    view = obj(
        dict(
            items=many(
                obj(
                    dict(
                        id=UUID,
                        label=TEXT,
                        area=TEXT,
                        confirmed=BOOL,
                        favorite=BOOL,
                        version=NUMBER,
                    )
                )
            ),
            zones=many(obj(dict(area=TEXT, lon=position, lat=position))),
        )
    )
    schemas["HomeFavoriteChoice"] = obj(dict(home=UUID, version=NUMBER, favorite=BOOL))
    ops["me/home-locations", "get"] = (
        "Lieux familiaux et centres de secteurs publics",
        None,
        view,
    )
    ops["me/home-locations", "post"] = (
        "Modifier les favoris des lieux du parent",
        "HomeFavoriteChoice",
        view,
    )
