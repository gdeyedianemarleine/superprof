"""F45. Le parent conserve une référence privée, sans abonnement à la présence."""

from uuid import UUID

from django.db import transaction

from .common import limit, one, require
from .models import Account, Favorite
from .profiles import public_catalog, searched_profile

ROUTES = {"me/favorites": "GET POST", "me/favorites/<uuid:id>": "DELETE"}
MAX_FAVORITES = 50


def listing(owner):
    ids = list(
        owner.favorites.filter(tutor__fixture=owner.fixture)
        .order_by("-created", "-pk")
        .values_list("tutor_id", flat=True)[:MAX_FAVORITES]
    )
    profiles = public_catalog(owner, ids)
    items = []
    for tutor in ids:
        key = str(tutor)
        profile = profiles.get(key)
        # Permettre le retrait même si le profil n'est plus visible, sans
        # indiquer la cause (blocage, retrait d'offre, suspension…).
        items.append(
            dict(available=True, **profile)
            if profile
            else dict(tutor=key, available=False)
        )
    return dict(items=items, limit=MAX_FAVORITES)


@transaction.atomic
def handle(r, p, id, s, d):
    require(s.role == "parent", "Rôle interdit.", 403)
    require(not r.query_params)
    if r.method == "GET":
        require(not d)
        limit(f"favorites-list:{s.owner_id}", 120, 60)
        return listing(s.owner)

    limit(f"favorites-change:{s.owner_id}", 60, 60)
    # Sérialiser les ajouts et retraits du même parent pour garantir le quota.
    owner = one(
        Account.objects.select_for_update(),
        pk=s.owner_id,
        active=True,
        roles__contains=["parent"],
    )
    if r.method == "DELETE":
        require(not d)
        owner.favorites.filter(tutor_id=id).delete()
        return dict(tutor=str(id), saved=False)

    require(set(d) == {"search", "offer"})
    require(all(isinstance(v, str) for v in d.values()))
    profile = searched_profile(s, UUID(d["search"]), str(UUID(d["offer"])))
    tutor = profile["tutor"]
    if not owner.favorites.filter(tutor_id=tutor).exists():
        require(
            owner.favorites.count() < MAX_FAVORITES,
            "Retirez un favori avant d’en ajouter un autre.",
            409,
        )
        Favorite.objects.create(owner=owner, tutor_id=tutor)
    return dict(tutor=tutor, saved=True)
