"""Référentiels et vue expurgée des opérations du personnel."""

from datetime import date, datetime, time, timedelta

from django.db.models import Q
from django.utils import timezone

from .common import audit, one, require
from . import zones
from .subjects import add_subjects
from .models import Account, Event, Subject

ROUTES = {
    "admin/zones": "GET POST",
    "admin/zones/<uuid:id>": "POST",
    "admin/subjects": "GET POST",
    "admin/subjects/<uuid:id>": "POST",
    "admin/audit": "GET",
}
FIELDS = ("id", "title", "active", "version")
ROLES = {"admin": "Administration", "verifier": "Vérification", "support": "Assistance"}
# Ne jamais transmettre Event.action tel quel. Le journal contient aussi des
# références internes, des commandes de réservation et des notifications.
OPERATIONS = {
    **{message: message for message in (
        "Prise en charge d’un signalement", "Consultation confidentielle d’un incident",
        "Transmission interne d’un incident prioritaire", "Avertissement de conduite",
        "Clôture après examen du signalement", "Clôture sans suite du signalement",
    )},
    "Publication référentiel pédagogique": "Publication référentiel pédagogique",
    "Brouillon référentiel pédagogique": "Brouillon référentiel pédagogique",
    "Retrait référentiel pédagogique": "Retrait référentiel pédagogique",
    "Invitation répétiteur disponible": "Invitation répétiteur créée",
    "Invitation répétiteur retirée": "Invitation répétiteur retirée",
    "Export agrégé des demandes": "Export agrégé des demandes",
    **{
        label: label
        for label in (
            "Consultation de la disponibilité de l’assistance",
            "Affectation assistance · Répartition de la charge",
            "Affectation assistance · Relève",
            "Affectation assistance · Priorité",
            "Affectation assistance · Conflit d’intérêts",
        )
    },
    **{
        f"Consultation dossier · {section} · {reason}": f"Dossier · {section} · {reason}"
        for section in ("Synthèse", "Prestations", "Modifications")
        for reason in ("Assistance", "Contrôle interne", "Litige")
    },
    "Formule enregistrée": "Enregistrement d’une formule",
    **{x: x for x in ("Modèle campagne", "Programmation campagne", "Retrait campagne")},
    "Export pilotage pdf": "Export du pilotage en PDF",
    "Export pilotage xlsx": "Export du pilotage en XLSX",
    "Consultation CV": "Consultation d’un CV",
    "Brouillon de recrutement": "Création d’une annonce",
    "Publication offre": "Publication d’une annonce",
    "Archivage offre": "Archivage d’une annonce",
    "Mise à jour emploi ou formation": "Décision sur un dossier de candidature",
    **{
        x: x for x in ("Création CMS", "Révision CMS", "Publication CMS", "Retrait CMS")
    },
    **{
        x: x
        for x in (
            "Lecture contact",
            "Prise en charge contact",
            "Clôture contact",
            "Indésirable contact",
        )
    },
    **{x: x for x in ("Secteur actif", "Secteur suspendu", "Secteur créé")},
    "Compte suspendu": "Compte suspendu",
    "Compte réactivé": "Compte réactivé",
    "Session individuelle révoquée": "Session individuelle révoquée",
    "Permissions modifiées": "Permissions modifiées",
    "Sessions révoquées": "Sessions révoquées",
    "Rôle support attribué": "Accès assistance accordé",
    "Rôle support retiré": "Accès assistance retiré",
    "Rôle verifier attribué": "Accès vérification accordé",
    "Rôle verifier retiré": "Accès vérification retiré",
    "Message masqué": "Message masqué",
    "Message rétabli": "Message rétabli",
    "Masquage de message confirmé": "Masquage de message confirmé",
    "Avis masqué": "Avis masqué",
    "Avis rétabli": "Avis rétabli",
    "Masquage confirmé": "Masquage confirmé",
    "Matière créée": "Matière créée",
    "Matière activée": "Matière activée",
    "Matière désactivée": "Matière désactivée",
    "Lecture pièce": "Consultation d’un justificatif",
    "Justificatif validé": "Validation d’un justificatif",
    "Présentation contrôlée": "Contrôle de la présentation",
    "Refus du dossier": "Refus du dossier",
    "Validation": "Validation d’un profil",
    "Révocation": "Révocation d’un profil",
    "En cours": "Prise en charge d’un dossier",
    "Décision": "Décision sur un dossier",
    "Recours": "Réexamen d’un dossier",
    "Clôturé": "Clôture d’un dossier",
    "Réponse à votre demande de confidentialité": "Réponse à une demande de confidentialité",
    "Session révoquée": "Révocation d’une session",
}
PAGE_SIZE = 100


def journal(params, fixture):
    require(set(params) <= {"date", "agent", "operation"}, "Filtre inconnu.")
    staff = (
        Account.objects.filter(
            Q(roles__contains=["admin"])
            | Q(roles__contains=["support"])
            | Q(roles__contains=["verifier"])
        )
        .filter(fixture=fixture)
        .values_list("id", "roles")
        .order_by("id")
    )
    aliases = {}
    for identifier, roles in staff:
        label = next(label for role, label in ROLES.items() if role in roles)
        aliases[str(identifier)] = f"{label} · {identifier.hex[:8]}"
    operations = sorted(OPERATIONS.values())
    agent, operation, day = (params.get(key) for key in ("agent", "operation", "date"))
    # Seuls les libellés publics et les identifiants des agents sont filtrables.
    if agent:
        require(agent in aliases, "Agent invalide.")
    if operation:
        require(operation in operations, "Opération invalide.")
    events = Event.objects.filter(
        actor_id__in=[agent] if agent else aliases.keys(),
        action__in=[
            key
            for key, value in OPERATIONS.items()
            if not operation or value == operation
        ],
    )
    if day:
        parsed = date.fromisoformat(day)
        require(parsed.isoformat() == day, "Date invalide.")
        start = datetime.combine(
            parsed, time.min, tzinfo=timezone.get_default_timezone()
        )
        events = events.filter(
            created__gte=start, created__lt=start + timedelta(days=1)
        )
    rows = list(
        events.order_by("-created", "-id").values_list("created", "actor_id", "action")[
            : PAGE_SIZE + 1
        ]
    )
    return dict(
        agents=[dict(id=k, name=v) for k, v in aliases.items()],
        operations=operations,
        items=[
            dict(created=t, agent=aliases[str(uid)], operation=OPERATIONS[key])
            for t, uid, key in rows[:PAGE_SIZE]
        ],
        truncated=len(rows) > PAGE_SIZE,
    )


def handle(r, route, identifier, s, data):
    require(s.role == "admin", "Rôle interdit.", 403)
    if route.startswith("admin/zones"):
        return zones.handle(r, identifier, s.owner, data)
    if route == "admin/audit":
        return journal(r.query_params, s.owner.fixture)
    if r.method == "GET":
        return list(Subject.objects.order_by("title").values(*FIELDS))
    if route == "admin/subjects":
        require(set(data) == {"title"})
        created = add_subjects([data["title"]])
        require(created, "Cette matière existe déjà. Vérifiez le catalogue.", 409)
        subject = created[0]
        audit(s.owner, "Matière créée", subject)
        return {k: getattr(subject, k) for k in FIELDS}
    require(type(data.get("active")) is bool and type(data.get("version")) is int)
    subject = one(Subject.objects.select_for_update(), pk=identifier)
    require(data["version"] == subject.version, "Matière modifiée, actualisez.", 409)
    if subject.active != data["active"]:
        subject.active = data["active"]
        subject.version += 1
        subject.save(update_fields=["active", "version"])
        audit(
            s.owner,
            "Matière activée" if subject.active else "Matière désactivée",
            subject,
        )
    return {key: getattr(subject, key) for key in FIELDS}
