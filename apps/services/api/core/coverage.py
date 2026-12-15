"""F56. Couverture du premier résultat d’une recherche, par commune et matière."""

from datetime import date, timedelta

from django.db import transaction
from django.db.models import F, Sum
from django.utils import timezone

from .common import digest, now, require
from .coverage_models import SearchCoverage
from .models import Subject, ServiceZone

ROUTES = {"admin/coverage": "GET"}
THRESHOLD = 5
# Le secteur de recherche Angré appartient à la commune de Cocody.
from django.conf import settings

from .zones import communes


@transaction.atomic
def record(search, matched, *, subject=None):
    actor = search.session.owner
    area = (
        settings.CITY.communes.get(search.home.area)
        or ServiceZone.objects.filter(fixture=actor.fixture, label=search.home.area)
        .values_list("locality", flat=True)
        .first()
    )
    if (
        not area
        or search.session.role != "parent"
        or {"support", "verifier", "admin"}.intersection(actor.roles)
    ):
        return
    day = timezone.localdate(search.created)
    subject = subject or search.filters["subject"]
    key = dict(day=day, fixture=actor.fixture, area=area, subject=subject)
    # Après le seuil, incrément atomique sans empreinte ni lecture de la ligne.
    if SearchCoverage.objects.filter(**key, eligible=True).update(
        searches=F("searches") + 1, empty=F("empty") + int(not matched)
    ):
        return
    cell, _ = SearchCoverage.objects.select_for_update().get_or_create(**key)
    cell.searches += 1
    cell.empty += int(not matched)
    if not cell.eligible:
        # Empreinte HMAC limitée à cette journée et à ce groupe, jamais exposée.
        token = digest(f"coverage:{day}:{actor.fixture}:{area}:{subject}:{actor.pk}")
        if token not in cell.fingerprints:
            cell.fingerprints.append(token)
        if len(cell.fingerprints) >= THRESHOLD:
            cell.fingerprints = []
            cell.eligible = True
    cell.save(update_fields=["searches", "empty", "eligible", "fingerprints"])


def cleanup():
    # Les petits groupes clos ne seront jamais publiables.
    SearchCoverage.objects.filter(
        day__lt=timezone.localdate(now()), eligible=False
    ).delete()


def period(params):
    try:
        end = date.fromisoformat(
            params.get("end", timezone.localdate(now()).isoformat())
        )
        start = date.fromisoformat(
            params.get("start", (end - timedelta(days=29)).isoformat())
        )
    except (ValueError, OverflowError):
        require(False, "Période invalide.")
    require(
        start <= end and (end - start).days < 366, "Période de 366 jours au maximum."
    )
    for key, value in (("start", start), ("end", end)):
        require(
            key not in params or value.isoformat() == params[key],
            "Date attendue au format AAAA-MM-JJ.",
        )
    return start, end


def metrics(searches, empty):
    matched = searches - empty
    return dict(
        searches=searches,
        empty=empty,
        matched=matched,
        coverage=(100 * matched + searches // 2) // searches if searches else 0,
    )


def handle(r, p, id, s, d):
    require(s.role == "admin", "Rôle interdit.", 403)
    params = r.query_params
    require(
        set(params) <= {"start", "end", "area", "subject"}
        and all(len(params.getlist(k)) == 1 for k in params),
        "Filtre invalide.",
    )
    start, end = period(params)
    fixture = s.owner.fixture
    areas = sorted(set(communes(fixture).values()))
    subjects = list(Subject.objects.order_by("title").values_list("title", flat=True))
    # Seuil appliqué avant tout filtre et sur des groupes journaliers fixes.
    # Les totaux sont exclusivement la somme des lignes publiables.
    cells = SearchCoverage.objects.filter(
        fixture=fixture,
        eligible=True,
        day__range=(start, end),
        area__in=areas,
        subject__in=subjects,
    )
    for field, options in (("area", areas), ("subject", subjects)):
        if field in params:
            require(params[field] in options, "Filtre inconnu.")
            cells = cells.filter(**{field: params[field]})
    rows = (
        cells.values("area", "subject")
        .annotate(n=Sum("searches"), missing=Sum("empty"))
        .order_by("-missing", "area", "subject")
    )
    items = [
        dict(
            area=row["area"],
            subject=row["subject"],
            **metrics(row["n"], row["missing"]),
        )
        for row in rows
    ]
    return dict(
        start=start,
        end=end,
        fixture=fixture,
        threshold=THRESHOLD,
        areas=areas,
        subjects=subjects,
        totals=metrics(
            sum(x["searches"] for x in items), sum(x["empty"] for x in items)
        ),
        items=items,
    )
