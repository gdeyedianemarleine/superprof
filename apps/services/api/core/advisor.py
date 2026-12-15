"""Brouillons facultatifs via Ollama local à l'exploitant. Aucune saisie libre."""

import json
import os
import re
from datetime import timedelta
from http.client import HTTPException, HTTPSConnection
from time import monotonic

from django.conf import settings
from django.db import transaction
from django.db.models import F, Sum

from .advisor_models import AdvisorPolicy, AdvisorUsage
from .common import audit, limit, now, require

MINE = "me/advisor"
ADMIN = "admin/advisor"
ROUTES = {MINE: "GET POST", ADMIN: "GET POST"}
FIELDS = {
    "grade": (
        "Classe",
        [
            "CP1",
            "CP2",
            "CE1",
            "CE2",
            "CM1",
            "CM2",
            "6e",
            "5e",
            "4e",
            "3e",
            "2nde",
            "1re",
            "Terminale",
        ],
    ),
    "subject": (
        "Matière",
        [
            "Français",
            "Mathématiques",
            "Anglais",
            "Histoire-géographie",
            "SVT",
            "Physique-chimie",
            "Philosophie",
        ],
    ),
    "focus": (
        "Objectif",
        [
            "Comprendre la leçon",
            "Consolider les bases",
            "Gagner en autonomie",
            "S’entraîner avant une évaluation",
        ],
    ),
    "obstacle": (
        "Point à travailler",
        [
            "Lecture des consignes",
            "Mémorisation",
            "Raisonnement",
            "Méthode",
            "Concentration",
        ],
    ),
    "level": (
        "Observation",
        ["Notions à reprendre", "Réussite avec aide", "Réussite autonome", "À évaluer"],
    ),
    "duration": (
        "Durée",
        ["15 minutes", "30 minutes", "1 heure", "1 heure 30", "2 heures"],
    ),
    "frequency": ("Séances par semaine", ["1", "2", "3", "4"]),
    "budget": (
        "Plafond mensuel indicatif",
        [
            "10 000 F CFA",
            "20 000 F CFA",
            "30 000 F CFA",
            "50 000 F CFA",
            "80 000 F CFA",
        ],
    ),
    "priority": (
        "Critère complémentaire",
        ["Proximité", "Disponibilités", "Budget", "Expérience pédagogique"],
    ),
    "exam": ("Examen", ["CEPE", "BEPC", "Baccalauréat"]),
    "stage": (
        "Étape",
        ["Recherche", "Réservation", "Préparation de la séance", "Suivi des progrès"],
    ),
    "trend": (
        "Tendance observée",
        ["Hausse", "Stabilité", "Baisse", "Données insuffisantes"],
    ),
    "activity": (
        "Indicateur",
        ["Recherches", "Séances terminées", "Demandes non pourvues", "Candidatures"],
    ),
    "topic": (
        "Thème observé",
        [
            "Ponctualité",
            "Qualité du suivi",
            "Clarté des explications",
            "Disponibilités",
            "Déplacement",
        ],
    ),
    "tone": (
        "Tendance des retours",
        ["Favorable", "Mitigée", "Défavorable", "Trop peu de retours"],
    ),
    "area": ("Contexte", ["Centre urbain", "Périphérie", "Zone rurale"]),
}
# Libellés, champs autorisés et consignes exclusivement définis côté serveur.
TASKS = {
    "parent": {
        "search": (
            "Préparer une recherche",
            "grade subject focus priority",
            "Prépare des critères de recherche d'un répétiteur à domicile. Priorité à la matière et au niveau, puis à la proximité. Ne cite aucun profil.",
        ),
        "needs": (
            "Clarifier le besoin",
            "grade subject obstacle level",
            "Propose trois questions pour cerner le besoin sans établir de diagnostic.",
        ),
        "hours": (
            "Répartir le temps de travail",
            "grade subject focus frequency",
            "Propose des durées adaptées avec pauses, à confirmer par le répétiteur.",
        ),
        "revision": (
            "Programme de révision",
            "grade subject duration frequency",
            "Propose une semaine de révision avec des pauses et des objectifs observables.",
        ),
        "budget": (
            "Préparer un budget",
            "budget frequency",
            "Calcule un plafond par séance sur quatre semaines, déplacement inclus. Montre le calcul. N'annonce aucun tarif réel.",
        ),
        "compare": (
            "Comparer des offres",
            "subject grade priority",
            "Établis une grille de comparaison sans note automatique ni nom de personne.",
        ),
        "home": (
            "Conseils à la maison",
            "grade obstacle",
            "Propose deux habitudes réalistes sans matériel payant.",
        ),
        "practice": (
            "Exercice à la maison",
            "grade subject level",
            "Donne un exercice court et un corrigé à part, à relire avec l’enseignant.",
        ),
        "exam": (
            "Préparer un examen",
            "exam obstacle frequency",
            "Propose un planning de préparation à l'examen sans inventer de date ou de règle officielle.",
        ),
        "help": (
            "Utiliser MINPROF",
            "stage",
            "Prépare une liste de vérifications pour cette étape, sans inventer d'écran ou de lien. Les coordonnées sont confidentielles jusqu'à l'accord.",
        ),
    },
    "teacher": {
        "lesson": (
            "Préparer un cours",
            "grade subject duration focus",
            "Découpe la séance en découverte, pratique et vérification, avec le temps de chaque étape.",
        ),
        "exercise": (
            "Exercices et corrigés",
            "grade subject level",
            "Propose deux exercices progressifs, puis leurs corrigés expliqués.",
        ),
        "adapt": (
            "Adapter la difficulté",
            "grade subject obstacle level",
            "Décline une activité en deux niveaux de difficulté.",
        ),
        "revision": (
            "Révisions",
            "grade subject focus duration",
            "Propose un court test de rappel et ses réponses expliquées.",
        ),
        "remedy": (
            "Remédiation",
            "grade subject obstacle",
            "Suggère une question pour vérifier l'obstacle puis une activité de remédiation.",
        ),
        "feedback": (
            "Appréciation constructive",
            "grade subject level focus",
            "Rédige un modèle d’appréciation bienveillante en laissant les exemples à compléter.",
        ),
        "report": (
            "Trame de rapport",
            "grade subject level obstacle",
            "Prépare une trame pour le parent avec les rubriques acquis, difficultés et suite. Laisse les faits à compléter.",
        ),
        "methods": (
            "Méthodes pédagogiques",
            "grade subject obstacle",
            "Compare deux méthodes pédagogiques adaptées au point choisi.",
        ),
        "planning": (
            "Planning pédagogique",
            "grade subject duration frequency",
            "Propose une progression sur deux semaines sans fixer de rendez-vous.",
        ),
    },
    "admin": {
        "demand": (
            "Scénarios de demande",
            "area trend activity",
            "Propose deux scénarios prudents pour la demande à partir de la tendance déclarée. Ne présente pas de prévision chiffrée.",
        ),
        "zones": (
            "Couverture territoriale",
            "area trend",
            "Propose une démarche pour vérifier la couverture, sans inventer de localité.",
        ),
        "support": (
            "Réponse du support",
            "topic tone",
            "Prépare une trame de réponse courtoise sans promesse, demande de données personnelles ou engagement financier.",
        ),
        "content": (
            "Préparer un contenu",
            "stage topic",
            "Prépare une courte fiche de conseils sur les cours à domicile.",
        ),
        "reviews": (
            "Analyse des retours",
            "topic tone",
            "Suggère deux hypothèses et les vérifications à effectuer sur les avis. Ne cite aucun avis.",
        ),
        "summary": (
            "Trame de synthèse",
            "topic trend",
            "Prépare une trame de synthèse de rapports, avec des champs à compléter, sans inventer de résultats.",
        ),
        "activity": (
            "Rapport d’activité",
            "activity trend area",
            "Rédige une trame d'analyse du signal déclaré, limites et actions de vérification humaine.",
        ),
        "prices": (
            "Étudier les tarifs",
            "area trend",
            "Propose les critères d'une étude tarifaire sans fixer de prix ou de commission.",
        ),
    },
}


def _config():
    url = os.getenv("MINPROF_OLLAMA_URL", "")
    token = os.getenv("MINPROF_OLLAMA_TOKEN", "")
    model = os.getenv("MINPROF_OLLAMA_MODEL", "")
    match = re.fullmatch(r"https://((?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,})/?", url)
    if (
        os.getenv("MINPROF_OLLAMA_ENABLED") == "true"
        and match
        and re.fullmatch(r"[!-~]{24,512}", token)
        and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,95}", model)
        and "cloud" not in model.lower()
    ):
        return match.group(1), token, model
    return None


def _transport(host, token, body):
    if settings.TESTING:
        raise OSError("Réseau interdit pendant les tests.")
    conn = HTTPSConnection(host, timeout=7)
    started = monotonic()
    try:
        conn.request(
            "POST",
            "/api/generate",
            json.dumps(body).encode(),
            {
                "Authorization": "Bearer " + token,
                "Content-Type": "application/json",
                "Accept": "application/json",
            },
        )
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError()
        content = response.read(32769)
        if len(content) > 32768 or monotonic() - started > 9:
            raise ValueError()
        return json.loads(content.decode("utf-8"))
    finally:
        conn.close()


def _generate(cfg, prompt):
    host, token, model = cfg
    data = _transport(
        host,
        token,
        {
            "model": model,
            "stream": False,
            "think": False,
            "system": (
                "Assistant pédagogique en Côte d’Ivoire. Rédige en français simple un brouillon "
                "de 150 mots maximum, sans nom, contact, lien, diagnostic ni donnée inventée. "
                "Ne décide jamais d'un paiement, d'une sanction, d'un recrutement ou d'une note. "
                "Réponds uniquement par le texte à relire."
            ),
            "prompt": prompt,
            "options": {"temperature": 0.2, "num_predict": 384, "num_ctx": 2048},
        },
    )
    if (
        not isinstance(data, dict)
        or data.get("done") is not True
        or data.get("done_reason") == "length"
    ):
        raise ValueError()
    text = data.get("response")
    counts = [data.get(k) for k in ("prompt_eval_count", "eval_count")]
    if (
        not isinstance(text, str)
        or not 1 <= len(text.strip()) <= 2400
        or re.search(
            r"(?i)https?://|www\.|@|(?:\d[ .-]?){10}|[\x00-\x08\x0b\x0c\x0e-\x1f\u202a-\u202e\u2066-\u2069]",
            text,
        )
        or any(type(n) is not int or n < 0 for n in counts)
        or counts[0] > 2048
        or counts[1] > 384
    ):
        raise ValueError()
    return text.strip(), sum(counts)


def _overview():
    start = now().date() - timedelta(days=29)
    stats = (
        AdvisorUsage.objects.filter(day__gte=start, day__lte=now().date())
        .values("role")
        .annotate(n=Sum("calls"), errors=Sum("failures"), units=Sum("tokens"))
    )
    counts = {x["role"]: x for x in stats}
    policies = AdvisorPolicy.objects.in_bulk()
    roles = []
    for role in TASKS:
        policy = policies.get(role, AdvisorPolicy(role=role))
        usage = counts.get(role, {})
        roles.append(
            dict(
                role=role,
                enabled=policy.enabled,
                version=policy.version,
                calls=usage.get("n", 0),
                failures=usage.get("errors", 0),
                tokens=usage.get("units", 0),
            )
        )
    return dict(configured=bool(_config()), days=30, roles=roles)


def _record(role, failed, tokens):
    row, _ = AdvisorUsage.objects.get_or_create(day=now().date(), role=role)
    AdvisorUsage.objects.filter(pk=row.pk).update(
        calls=F("calls") + 1,
        failures=F("failures") + int(failed),
        tokens=F("tokens") + tokens,
    )


def _catalog(role, policy):
    tasks = []
    keys = set()
    for key, (label, fields, _) in TASKS[role].items():
        tasks.append(dict(key=key, label=label, fields=fields.split()))
        keys.update(fields.split())
    fields = [
        dict(key=name, label=label, choices=values)
        for name, (label, values) in FIELDS.items()
        if name in keys
    ]
    return dict(
        role=role,
        configured=bool(_config()),
        enabled=policy.enabled,
        tasks=tasks,
        fields=fields,
    )


def handle(r, p, id, s, d):
    require(
        s.sms_verified and not s.owner.fixture and s.role in TASKS,
        "Accès à l’assistant interdit.",
        403,
    )
    if p == ADMIN or s.role == "admin":
        require(
            s.role == "admin"
            and s.owner.roles == ["admin"]
            and r.headers.get("X-Mobile") != "1",
            "Administration Web requise.",
            403,
        )
    require(not r.query_params)
    limit(f"advisor:{s.owner_id}", 60, 60)
    if p == ADMIN:
        if r.method == "POST":
            require(
                set(d) == {"role", "enabled", "version"}
                and d["role"] in TASKS
                and type(d["enabled"]) is bool
                and type(d["version"]) is int
                and d["version"] >= 0
            )
            require(
                not d["enabled"] or _config(),
                "Configurez le serveur Ollama avant activation.",
                409,
            )
            policy, _ = AdvisorPolicy.objects.select_for_update().get_or_create(
                role=d["role"]
            )
            require(d["version"] == policy.version, "Réglage modifié. Actualisez.", 409)
            if d["enabled"] != policy.enabled:
                policy.enabled = d["enabled"]
                policy.version += 1
                policy.save()
                audit(
                    s.owner,
                    (
                        "Assistant activé • "
                        if policy.enabled
                        else "Assistant désactivé • "
                    )
                    + policy.role,
                    s.owner,
                )
        else:
            require(not d)
        return _overview()

    role = s.role
    policy = AdvisorPolicy.objects.filter(role=role).first() or AdvisorPolicy(role=role)
    if r.method == "GET":
        require(not d)
        return _catalog(role, policy)
    require(
        set(d) == {"task", "answers"}
        and d["task"] in TASKS[role]
        and type(d["answers"]) is dict
    )
    _, fields, instruction = TASKS[role][d["task"]]
    answers = d["answers"]
    require(
        set(answers) == set(fields.split())
        and all(value in FIELDS[k][1] for k, value in answers.items()),
        "Utilisez uniquement les choix proposés pour cette tâche.",
    )
    cfg = _config()
    require(policy.enabled and cfg, "Assistant indisponible pour ce rôle.", 409)
    prompt = (
        instruction
        + "\n"
        + "\n".join(FIELDS[k][0] + " : " + answers[k] for k in fields.split())
    )
    limit(f"advisor-minute:{s.owner_id}", 4, 60)
    limit(f"advisor-day:{s.owner_id}", 25, 86400)
    limit("advisor-total", 1000, 86400)
    result = {}

    def create():
        # Après validation de la transaction, hors verrou des comptes et sans conserver de brouillon.
        try:
            draft, tokens = _generate(cfg, prompt)
        except (HTTPException, OSError, ValueError, OverflowError, RecursionError):
            _record(role, True, 0)
            result["error"] = (
                "Brouillon indisponible. Réessayez dans quelques instants."
            )
            return
        _record(role, False, tokens)
        if not AdvisorPolicy.objects.filter(
            role=role, enabled=True, version=policy.version
        ).exists():
            result["error"] = "Assistant désactivé ou réglage modifié."
            return
        result["draft"] = draft

    transaction.on_commit(create)
    return result
