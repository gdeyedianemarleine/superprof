def register(ops, schemas, filters):
    from .contract import MONTH, NUMBER, obj
    from .teacher_goals import ROOT, MAX

    amount = dict(NUMBER, maximum=MAX)
    fields = dict(month=MONTH, goal=amount, costs=amount, version=NUMBER)
    pair = obj(dict(value=NUMBER, total=NUMBER))
    result = obj(
        dict(
            **fields,
            paid=NUMBER,
            commission=NUMBER,
            result=dict(type="integer"),
            attendance=pair,
            punctuality=pair,
            response=pair,
            retention=pair
        )
    )
    filters[ROOT] = dict(month=MONTH)
    schemas["TeacherGoal"] = obj(fields)
    ops[ROOT, "get"] = ("Bilan personnel mensuel du répétiteur", None, result)
    ops[ROOT, "post"] = (
        "Modifier son objectif et ses dépenses en XOF",
        "TeacherGoal",
        result,
    )
