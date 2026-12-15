"""Fiche familiale confidentielle, indépendante des informations de réservation."""

from django.core.paginator import Paginator

from .common import audit, now, one, open_box, require, seal
from .learner_models import LearnerDetails

ROUTES = {"household/learners/<uuid:id>/details": "GET PUT"}
LIMITS = {
    "first_name": 60,
    "school": 120,
    "level": 60,
    "stream": 30,
    "difficulties": 300,
    "bulletin": 1000,
    "goals": 500,
    "availability": 300,
    "preferences": 300,
}


def validate(fields):
    require(isinstance(fields, dict) and set(fields) == set(LIMITS) | {"age"})
    age = fields["age"]
    require(
        age is None or (type(age) is int and 1 <= age <= 99),
        "L’âge doit être compris entre 1 et 99 ans.",
    )
    for key, limit in LIMITS.items():
        value = fields[key]
        require(isinstance(value, str) and len(value) <= limit and "\0" not in value)
    return {k: fields[k].strip() for k in LIMITS} | {"age": age}


def handle(r, p, id, s, d):
    require(s.role == "parent", "Accès réservé au parent.", 403)
    children = s.owner.child_set
    read = r.method == "GET"
    child = one(children if read else children.select_for_update(), pk=id)
    record = LearnerDetails.objects.filter(child=child).first() or LearnerDetails(
        child=child
    )
    fields = (
        open_box(record.encrypted)
        if record.version
        else dict.fromkeys(LIMITS, "") | {"age": None}
    )
    if read:
        params = r.query_params
        require(set(params) <= {"page"} and len(params.getlist("page")) <= 1)
        page = params.get("page", "1")
        require(
            page.isascii() and page.isdigit() and 0 < len(page) <= 3 and int(page) > 0
        )
        history = Paginator(record.history, 10).get_page(int(page))
        return dict(
            fields=fields,
            version=record.version,
            page=history.number,
            pages=history.paginator.num_pages,
            history=list(history),
        )
    require(not r.query_params and set(d) == {"version", "fields"})
    require(
        type(d["version"]) is int and d["version"] == record.version,
        "Fiche modifiée ailleurs. Rouvrez-la avant de réessayer.",
        409,
    )
    updated = validate(d["fields"])
    changed = [k for k, value in updated.items() if fields[k] != value]
    if changed:
        record.version += 1
        record.encrypted = seal(updated)
        # Jamais d'ancienne valeur scolaire ni de prénom dans les journaux.
        entry = dict(date=now().isoformat(), changed=changed, version=record.version)
        record.history = [entry, *record.history[:99]]
        record.save()
        audit(s.owner, "Mise à jour de la fiche familiale", child)
    return dict(version=record.version)
