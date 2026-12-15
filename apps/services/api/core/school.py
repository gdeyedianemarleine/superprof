"""Résultats individuels. Les moyennes ne mélangent jamais les sources."""

import csv
import hashlib
from base64 import b64encode
from textwrap import wrap
import re
from .insights_export import pdf
from datetime import date, timedelta
from decimal import Decimal, ROUND_HALF_UP

from django.db.models import Exists, OuterRef
from django.utils import timezone
from .common import audit, banned, limit, now, one, open_box, require, seal
from .lessons import BEFORE, CHECK, DONE, REVIEW, RUN
from .models import Block, Booking, Child, Event, SchoolRecord, Subject, Ticket
from .public_text import clean_public, display_public

FAMILY = "school/learners/<uuid:id>"
LESSON = "school/lessons/<uuid:id>"
ROUTES = {FAMILY: "GET POST", LESSON: "GET POST"}


def decimal(value, minimum, maximum):
    require(type(value) in (int, float) and minimum <= value <= maximum)
    value = Decimal(str(value))
    require(value.as_tuple().exponent >= -2)
    return value


def rounded(value):
    return float(value.quantize(Decimal(".01"), rounding=ROUND_HALF_UP))


def statistics(rows):
    buckets = {}
    for item in rows:
        key = item["source"], item["subject"]
        group = buckets.setdefault(key, [])
        if item["score"] is None:
            continue
        value = Decimal(str(item["score"])) * 20 / item["scale"]
        item["normalized"] = rounded(value)
        group.append((value, Decimal(str(item["weight"]))))
    output = []
    for (source, subject), values in sorted(buckets.items()):
        total = sum(n * c for n, c in values)
        weights = sum(c for _, c in values)
        output.append(
            dict(
                source=source,
                subject=subject,
                count=len(values),
                average=rounded(total / weights) if weights else None,
                change=(
                    rounded(values[-1][0] - values[0][0]) if len(values) > 1 else None
                ),
                decline=len(values) > 1 and values[-1][0] < values[-2][0],
            )
        )
    return output


def period(params):
    require(
        set(params) <= {"period", "year"}
        and all(len(params.getlist(k)) == 1 for k in params)
    )
    today = timezone.localdate()
    selector = params.get("period", "year")
    if selector in ("week", "month"):
        require("year" not in params)
        start = (
            today.replace(day=1)
            if selector == "month"
            else today - timedelta(days=today.weekday())
        )
        return start, today
    require(selector == "year")
    raw = params.get("year", str(today.year))
    require(re.fullmatch(r"[0-9]{4}", raw))
    year = int(raw)
    require(2000 <= year <= today.year)
    return date(year, 1, 1), min(today, date(year, 12, 31))


def import_csv(s, child, text):
    require(isinstance(text, str) and 1 <= len(text.encode()) <= 16000)
    try:
        rows = list(
            csv.reader(text.lstrip("\ufeff").splitlines(), delimiter=";", strict=True)
        )
    except csv.Error:
        require(False, "Fichier CSV illisible.")
    require(
        2 <= len(rows) <= 51
        and rows[0]
        == ["date", "matiere", "type", "note", "bareme", "coefficient", "appreciation"],
        "Vérifiez les colonnes et le nombre de lignes du fichier CSV.",
    )
    for i, row in enumerate(rows[1:], 2):
        require(len(row) == 7, f"Ligne {i} incomplète.")
        day, subject, kind, score, scale, weight, comment = [v.strip() for v in row]
        require(
            re.fullmatch(r"[0-9]{1,4}", scale)
            and re.fullmatch(r"[0-9]{1,3}([.,][0-9]{1,2})?", weight)
            and (score == "ABS" or re.fullmatch(r"[0-9]{1,4}([.,][0-9]{1,2})?", score)),
            f"Note, barème ou coefficient invalide à la ligne {i}.",
        )
        token = hashlib.sha256(str((child.pk, row)).encode()).hexdigest()[:40]
        save(
            s,
            child,
            None,
            dict(
                token=token,
                subject=subject,
                kind=kind,
                day=day,
                score=None if score == "ABS" else float(score.replace(",", ".")),
                scale=int(scale),
                weight=float(weight.replace(",", ".")),
                comment=comment,
            ),
            imported=True,
        )
    return dict(year=max(row[0].strip()[:4] for row in rows[1:]))


def save(s, child, lesson, data, imported=False):
    token = data.get("token")
    require(isinstance(token, str) and re.fullmatch("[a-f0-9]{40}", token))
    if lesson:
        require(set(data) == {"token", "comment", "revision"})
        day = lesson.start.date()
        require(type(data["revision"]) is int)
        fields = dict(
            comment=clean_public(data["comment"], 400), revision=data["revision"]
        )
    else:
        require(
            set(data)
            == {
                "token",
                "day",
                "score",
                "scale",
                "weight",
                "subject",
                "comment",
                "kind",
            }
        )
        require(data["kind"] in ("Examen", "Devoir", "Interrogation"))
        require(
            isinstance(data["day"], str)
            and re.fullmatch(r"\d{4}-\d\d-\d\d", data["day"])
        )
        day = date.fromisoformat(data["day"])
        require(date(2000, 1, 1) <= day <= timezone.localdate())
        title = clean_public(data["subject"])
        require(Subject.objects.filter(title=title, active=True).exists())
        score, scale = data["score"], data["scale"]
        require(type(scale) is int and 1 <= scale <= 1000)
        if score is not None:
            decimal(score, 0, scale)
        decimal(data["weight"], 0.01, 100)
        fields = dict(
            subject=title,
            score=score,
            scale=scale,
            weight=data["weight"],
            kind=data["kind"],
            comment=clean_public(data["comment"], 400) if data["comment"] != "" else "",
        )
    if imported:
        fields["source"] = "import"
    old = SchoolRecord.objects.filter(author=s.owner, token=token).first()
    if old:
        require(
            old.child_id == child.pk
            and old.booking_id == getattr(lesson, "pk", None)
            and old.day == day
            and open_box(old.payload) == fields,
            "Saisie déjà utilisée.",
            409,
        )
        return {"saved": True}
    if lesson:
        require(
            fields["revision"]
            == SchoolRecord.objects.filter(booking=lesson).count() + 1,
            "Le rapport a été modifié. Actualisez.",
            409,
        )
    entry = SchoolRecord.objects.create(
        child=child,
        booking=lesson,
        author=s.owner,
        day=day,
        token=token,
        payload=seal(fields),
    )
    if lesson:
        audit(s.owner, "Complément au rapport pédagogique", entry, child.owner)
    else:
        audit(s.owner, "Résultat scolaire déclaré", entry)
    return {"saved": True}


def grade_summary(first, last, rows, stats):
    # Do not persist exports or include contact details, names, or free text.
    lines = [
        (f"Du {first} au {last}",),
        ("Document familial non officiel",),
        ("Les absences ne comptent pas dans la moyenne.",),
    ]
    sources = {
        "parent": "Déclaration du parent",
        "teacher": "Évaluation du répétiteur",
        "import": "Import familial non vérifié",
    }
    for stat in stats:
        source, subject = stat["source"], stat["subject"]
        average = stat["average"]
        lines.extend([("",), (sources[source],)])
        lines.extend((part,) for part in wrap(subject, 26))
        lines.append(
            ("Moyenne pondérée", "Sans note" if average is None else f"{average} / 20")
        )
        lines.append(("Date", "Épreuve", "Note", "Coefficient"))
        for row in rows:
            if (row["subject"], row["source"]) == (subject, source):
                score = (
                    "Absence"
                    if row["score"] is None
                    else f'{row["score"]} / {row["scale"]}'
                )
                lines.append((row["day"], row["kind"], score, row["weight"]))
    return dict(content=b64encode(pdf(lines, school=True)).decode("ascii"))


def attendance(bookings, first, last, stamp):
    # Un dossier du support peut concerner autre chose qu'un litige.
    # Une même réservation peut avoir plusieurs signalements et un état final.
    selected = (
        bookings.filter(
            state__in=[*BEFORE, RUN, CHECK, DONE, REVIEW, "Annulée"],
            start__date__range=(first, last),
            start__lte=stamp,
        )
        .annotate(
            dispute=Exists(
                Event.objects.filter(resource=OuterRef("pk"), action="dispute")
            ),
            absence=Exists(
                Ticket.objects.filter(booking_id=OuterRef("pk"), kind="absence")
            ),
        )
        .order_by("-start", "pk")
        .values("pk", "start", "state", "quote__filters__subject", "dispute", "absence")
    )
    rows = [
        dict(
            lesson=str(item["pk"]),
            start=item["start"].isoformat(),
            subject=display_public(item["quote__filters__subject"]),
            state=item["state"],
            dispute=item["dispute"],
            absence=item["absence"],
        )
        for item in selected
    ]
    completed = sum(row["state"] == DONE for row in rows)
    cancelled = sum(row["state"] == "Annulée" for row in rows)
    return dict(
        completed=completed,
        cancelled=cancelled,
        other=len(rows) - completed - cancelled,
        disputes=sum(row["dispute"] for row in rows),
        absences=sum(row["absence"] for row in rows),
        rows=rows,
    )


def handle(r, p, id, s, d):
    parent = p == FAMILY
    require(s.role == ("parent" if parent else "teacher"), "Accès refusé.", 403)
    write = r.method == "POST"
    lesson = None
    bookings = Booking.objects.filter(
        tutor__fixture=s.owner.fixture,
        quote__parent__fixture=s.owner.fixture,
    )
    if parent:
        children = Child.objects.filter(owner=s.owner)
        child = one(children.select_for_update() if write else children, pk=id)
        bookings = (
            bookings.filter(child=child, quote__parent=s.owner)
            .exclude(
                tutor_id__in=Block.objects.filter(owner=s.owner).values("target_id")
            )
            .exclude(
                tutor_id__in=Block.objects.filter(target=s.owner).values("owner_id")
            )
        )
        lessons = bookings.filter(state=DONE)
    else:
        lessons = bookings.filter(tutor=s.owner, state=DONE)
        lesson = one(
            lessons.select_for_update(of=("self",)) if write else lessons, pk=id
        )
        child = lesson.child
        require(
            child.owner_id == lesson.quote.parent_id
            and not banned(s.owner, child.owner),
            "Accès refusé.",
            403,
        )
        lessons = lessons.filter(child=child, quote__parent=child.owner)
    if write:
        limit("school-add:" + str(s.owner_id), 50, 600)
        if parent and set(d) == {"csv"}:
            limit("school-csv:" + str(s.owner_id), 5, 600)
            return import_csv(s, child, d["csv"])
        return save(s, child, lesson, d)

    params = r.query_params.copy()
    download = "export" in params
    if download:
        require(parent, "Export réservé à la famille.", 403)
        require(params.pop("export") == ["pdf"])
        limit("school-pdf:" + str(s.owner_id), 20, 600)
    first, last = period(params)
    rows, reports, additions = [], [], {}
    records = SchoolRecord.objects.filter(child=child, day__range=(first, last))
    if parent:
        for record in records.filter(booking=None, author=s.owner).order_by(
            "day", "created"
        ):
            rows.append(
                dict(day=record.day.isoformat(), source="parent")
                | open_box(record.payload)
            )
    for record in (
        ()
        if download
        else records.filter(booking__in=lessons).order_by("created", "id")
    ):
        additions.setdefault(record.booking_id, []).append(
            dict(**open_box(record.payload), created=record.created.isoformat())
        )
    for b in (
        lessons.filter(start__date__range=(first, last))
        .select_related("quote")
        .order_by("start", "id")
    ):
        title = b.quote.filters["subject"]
        day = b.start.date().isoformat()
        if b.assessment:
            rows.append(
                dict(
                    day=day,
                    subject=title,
                    source="teacher",
                    weight=1,
                    kind="Séance",
                    scale=b.assessment["scale"],
                    score=b.assessment["score"],
                    comment=display_public(b.assessment["comment"]),
                )
            )
        if download:
            continue
        reports.append(
            dict(
                lesson=str(b.pk),
                day=day,
                subject=title,
                original={k: display_public(v) for k, v in b.report.items()},
                additions=additions.get(b.pk, []),
            )
        )
    rows.sort(key=lambda row: row["day"])
    stats = statistics(rows)
    if download:
        require(rows, "Aucun résultat à exporter.")
        require(len(rows) <= 2000, "Sélectionnez une période plus courte.")
        audit(s.owner, "Export PDF des résultats scolaires", child)
        return grade_summary(first, last, rows, stats)
    audit(s.owner, "Consultation des résultats scolaires", child if parent else lesson)
    stamp = now()
    result = dict(
        start=first.isoformat(),
        end=last.isoformat(),
        updated=stamp.isoformat(),
        stats=stats,
        grades=rows,
        reports=reports,
    )
    if parent:
        result["attendance"] = attendance(bookings, first, last, stamp)
    return result
