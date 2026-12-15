def register(ops, schemas, filters):
    from .contract import obj, many, TEXT, NUMBER, BOOL

    items = many(obj(dict(subject=TEXT, grade=TEXT)))
    filters["public/tutor"] = dict(key=dict(TEXT, pattern="^[a-zA-Z0-9_-]{43}$"))
    ops["public/tutor", "get"] = (
        "Matières et niveaux partagés par lien",
        None,
        obj(dict(items=items)),
    )
    view = obj(dict(items=items, active=BOOL, key=TEXT, version=NUMBER))
    schemas["TutorLinkChoice"] = obj(dict(version=NUMBER, publish=BOOL))
    ops["me/tutor-link", "get"] = ("Aperçu du partage public", None, view)
    ops["me/tutor-link", "post"] = (
        "Créer, remplacer ou révoquer le lien public",
        "TutorLinkChoice",
        view,
    )
