"""Les canevas guident la rédaction, sans produire les réponses de l’élève."""

from django.core.paginator import Paginator
from django.db import IntegrityError, transaction
from django.db.models import F

from .common import audit, limit, one, require
from .public_text import clean_public
from .template_models import ReportTemplate, TemplateRevision

ADMIN = "admin/report-templates"
TEACHER = "me/report-templates"
EDIT = ADMIN + "/<uuid:id>"
ROUTES = {ADMIN: "GET POST", TEACHER: "GET", EDIT: "GET POST"}
FIELDS = ("acquis", "difficultés", "devoirs", "suite")


def view(row):
    return dict(
        id=row.template_id,
        version=row.version,
        title=row.title,
        published=row.published,
        prompts=row.prompts,
        created=row.created,
    )


@transaction.atomic
def save(actor, id, data):
    require(set(data) == {"title", "published", "prompts", "version"})
    require(type(data["published"]) is bool and type(data["version"]) is int)
    require(type(data["prompts"]) is dict and set(data["prompts"]) == set(FIELDS))
    title = clean_public(data["title"], 70)
    prompts = {key: clean_public(data["prompts"][key], 180) for key in FIELDS}
    if id:
        template = one(ReportTemplate.objects.select_for_update(), pk=id)
        require(
            data["version"] == template.version,
            "Modèle modifié. Actualisez la liste.",
            409,
        )
        template.version += 1
    else:
        require(data["version"] == 0)
        template = ReportTemplate()
    template.title = title
    template.published = data["published"]
    try:
        with transaction.atomic():
            template.save()
    except IntegrityError:
        require(False, "Ce titre existe déjà.", 409)
    row = TemplateRevision.objects.create(
        template=template,
        title=title,
        version=template.version,
        published=template.published,
        prompts=prompts,
    )
    audit(
        actor,
        (
            "Publication du modèle de bilan"
            if template.published
            else "Enregistrement du modèle non publié"
        ),
        row,
    )
    return view(row)


def handle(r, p, id, s, d):
    teacher = p == TEACHER
    require(
        s.sms_verified
        and not s.owner.fixture
        and (
            (teacher and s.role == "teacher" and s.owner.approved)
            or (
                not teacher
                and s.role == "admin"
                and s.owner.roles == ["admin"]
                and r.headers.get("X-Mobile") != "1"
            )
        ),
        "Accès au modèle refusé.",
        403,
    )
    params = r.query_params
    if r.method == "POST":
        require(not params and not teacher)
        limit(f"report-templates-edit:{s.owner_id}", 30, 60)
        return save(s.owner, id, d)
    limit(f"report-templates:{s.owner_id}", 60, 60)
    number = params.get("page", "1")
    require(
        not d
        and set(params) <= {"page"}
        and len(params.getlist("page")) <= 1
        and number.isascii()
        and number.isdigit()
        and len(number) <= 6
        and int(number) > 0
    )
    if id:
        template = one(ReportTemplate.objects, pk=id)
        rows = TemplateRevision.objects.filter(template=template).order_by("-version")
    else:
        rows = TemplateRevision.objects.filter(version=F("template__version")).order_by(
            "title", "pk"
        )
        if teacher:
            rows = rows.filter(published=True, template__published=True)
    page = Paginator(rows, 15).get_page(int(number))
    return dict(
        page=page.number,
        pages=page.paginator.num_pages,
        items=[view(item) for item in page],
    )
