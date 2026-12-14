"""Semaine et exceptions en heure locale d'Abidjan, bornes en minutes."""

from datetime import date
from .common import audit, require
from .models import Account


def normalize(calendar):
    require(isinstance(calendar, dict) and len(calendar) <= 373, "Agenda invalide.")
    result = {}
    exceptions = 0
    for day, periods in calendar.items():
        if day not in ("0", "1", "2", "3", "4", "5", "6"):
            exceptions += 1
            require(exceptions <= 366, "Limite de 366 exceptions datées.")
            try:
                valid = date.fromisoformat(day).isoformat() == day
            except (TypeError, ValueError):
                valid = False
            require(valid, "Date invalide. Utilisez une date au format AAAA-MM-JJ.")
        require(
            isinstance(periods, list) and len(periods) <= 24,
            "Limite de 24 plages par jour.",
        )
        for period in periods:
            require(
                isinstance(period, list)
                and len(period) == 2
                and all(type(n) is int for n in period)
                and 0 <= period[0] < period[1] <= 1440,
                "Vérifiez les heures de début et de fin.",
            )
        merged = []
        for start, end in sorted(periods):
            if merged:
                require(start >= merged[-1][1], "Deux plages se chevauchent.")
                if start == merged[-1][1]:
                    merged[-1][1] = end
                    continue
            merged.append([start, end])
        result[day] = merged
    return result


def update_schedule(owner, data):
    require(
        type(data.get("version")) is int and data["version"] > 0,
        "Version de l’agenda requise.",
    )
    calendar = normalize(data["calendar"])
    account = Account.objects.select_for_update().get(pk=owner.pk)
    require(account.active and "teacher" in account.roles, "Accès refusé.", 403)
    require(
        account.calendar_version == data["version"],
        "Agenda modifié sur un autre appareil. Fermez puis rouvrez l’agenda.",
        409,
    )
    if account.calendar != calendar:
        account.calendar = calendar
        account.calendar_version += 1
        account.save(update_fields=["calendar", "calendar_version"])
        audit(account, "Agenda mis à jour", account)
    return dict(version=account.calendar_version)
