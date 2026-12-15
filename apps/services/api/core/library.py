"""R131–138. Espace personnel, distinct des fiches transmises lors des séances."""

import re
from unicodedata import normalize
from .common import audit, clean, limit, one, open_box, require, seal
from .models import TeachingResource
from .public_text import has_contact

ROOT = "me/library"
ROUTES = {ROOT: "GET POST", ROOT + "/<uuid:id>": "GET PUT"}
KINDS = (
    "Cours",
    "Exercice",
    "Fiche",
    "Questionnaire",
    "QCM",
    "Interrogation",
    "Devoir surveillé",
    "Corrigé",
)
PAGE = 15


def text(value, maximum, multiline=False):
    value = clean(value, maximum)
    allowed = "\u00a0\u202f" + ("\r\n\t" if multiline else "")
    require(all(c.isprintable() or c in allowed for c in value), "Texte brut attendu.")
    return value


def validate(d):
    require(
        set(d)
        == {"kind", "title", "subject", "grade", "body", "questions", "correction"}
    )
    require(d["kind"] in KINDS)
    metadata = {
        key: text(d[key], length)
        for key, length in (("title", 100), ("subject", 64), ("grade", 40))
    }
    statement = dict(body=text(d["body"], 12000, True), questions=[])
    solution = dict(
        correction=text(d["correction"], 8000, True) if d["correction"] != "" else "",
        answers=[],
    )
    questions = d["questions"]
    require(isinstance(questions, list))
    if d["kind"] == "QCM":
        require(1 <= len(questions) <= 20, "Prévoyez de 1 à 20 questions.")
    else:
        require(not questions)
    for q in questions:
        require(isinstance(q, dict) and set(q) == {"prompt", "choices", "answer"})
        require(isinstance(q["choices"], list) and 2 <= len(q["choices"]) <= 6)
        choices = [text(v, 200) for v in q["choices"]]
        require(
            len({normalize("NFKC", v).casefold() for v in choices}) == len(choices),
            "Les choix doivent être distincts.",
        )
        answer = q["answer"]
        require(
            type(answer) is int and 0 <= answer < len(choices),
            "Sélectionnez la bonne réponse.",
        )
        statement["questions"].append(
            dict(prompt=text(q["prompt"], 500), choices=choices)
        )
        solution["answers"].append(answer)
    return dict(
        kind=d["kind"],
        metadata=seal(metadata),
        statement=seal(statement),
        solution=seal(solution),
    )


def summary(item):
    return dict(
        id=item.pk,
        kind=item.kind,
        version=item.version,
        updated=item.updated,
        **open_box(item.metadata)
    )


def handle(r, p, id, s, d):
    require(
        s.role == "teacher" and s.sms_verified and not s.owner.fixture,
        "Connexion répétiteur par SMS requise.",
        403,
    )
    owned = TeachingResource.objects.filter(owner=s.owner)
    q = r.query_params
    require(all(len(q.getlist(k)) == 1 for k in q))
    if r.method == "GET":
        require(not d)
        if p == ROOT:
            require(
                set(q) <= {"kind", "page"}
                and re.fullmatch(r"[1-9][0-9]{0,5}", q.get("page", "1"))
            )
            if "kind" in q:
                require(q["kind"] in KINDS)
                owned = owned.filter(kind=q["kind"])
            start = (int(q.get("page", "1")) - 1) * PAGE
            items = list(
                owned.defer("statement", "solution").order_by("-updated", "-pk")[
                    start : start + PAGE + 1
                ]
            )
            return dict(
                items=[summary(item) for item in items[:PAGE]], more=len(items) > PAGE
            )
        require(not q or q.dict() in ({"answers": "1"}, {"offline": "1"}))
        item = one(owned, pk=id)
        result = summary(item) | open_box(item.statement)
        if "offline" in q:
            limit(f"offline-resource:{s.owner_id}", 30, 60)
            require(item.kind != "Corrigé", "Le corrigé reste privé.", 403)
            fields = [result[k] for k in ("title", "grade", "subject", "body")]
            for question in result["questions"]:
                fields.extend([question["prompt"], *question["choices"]])
            require(
                not any(has_contact(field) for field in fields),
                "Retirez les coordonnées et les liens avant tout export.",
            )
            audit(s.owner, "Préparation d’un support hors connexion", item)
        if "answers" in q:
            result.update(open_box(item.solution))
        return result
    require(not q)
    limit("library:" + str(s.owner_id), 60, 600)
    if p == ROOT:
        item = TeachingResource(owner=s.owner)
    else:
        item = one(owned.select_for_update(), pk=id)
        require(type(d.get("version")) is int)
        require(
            d.pop("version") == item.version,
            "Document modifié. Rouvrez la dernière version.",
            409,
        )
        item.version += 1
    for key, value in validate(d).items():
        setattr(item, key, value)
    item.save()
    audit(s.owner, "Ressource pédagogique enregistrée", item)
    return summary(item)
