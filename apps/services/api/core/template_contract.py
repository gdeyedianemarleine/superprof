def register(ops, schemas, filters):
    from .contract import BOOL, NUMBER, STAMP, TEXT, UUID, VERSION, many, obj
    from .report_templates import FIELDS

    form = dict(
        title=dict(TEXT, minLength=1, maxLength=70),
        prompts=dict(
            obj({key: dict(TEXT, minLength=1, maxLength=180) for key in FIELDS}),
            additionalProperties=False,
        ),
        published=BOOL,
        version=NUMBER,
    )
    schemas["ReportTemplateForm"] = dict(obj(form), additionalProperties=False)
    row = obj(dict(form, id=UUID, created=STAMP))
    for path, label in (
        ("me/report-templates", "Canevas publiés pour le répétiteur"),
        ("admin/report-templates", "Modèles pédagogiques"),
        ("admin/report-templates/{id}", "Historique des versions du modèle"),
    ):
        filters[path] = dict(page=VERSION)
        ops[path, "get"] = (
            label,
            None,
            obj(dict(page=VERSION, pages=VERSION, items=many(row))),
        )
        if path.startswith("admin/"):
            ops[path, "post"] = (
                "Enregistrer une version du canevas",
                "ReportTemplateForm",
                row,
            )
