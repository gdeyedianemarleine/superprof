"""Contrat de la carte des secteurs de service."""


def register(ops, schemas, filters):
    from .contract import NUMBER, STAMP, TEXT, VERSION, many, obj

    route = "admin/coverage-map"
    filters[route] = dict(days=dict(VERSION, enum=[7, 30, 90], default=30))
    group = obj(
        dict(
            area=TEXT,
            lat={"type": "number"},
            lon={"type": "number"},
            demand=dict(NUMBER, nullable=True),
            empty=dict(NUMBER, nullable=True),
            emptyRateBp=dict(
                NUMBER,
                maximum=10000,
                nullable=True,
                description="Part des recherches par matière sans résultat en centièmes de pourcentage, arrondie. Nulle si aucune demande publiable.",
            ),
            priority=dict(
                VERSION,
                nullable=True,
                description="Rang parmi les localités avec demandes sans résultat, par volume décroissant puis taux exact décroissant, ex æquo conservés. Aucun rang si la demande est masquée ou si les recherches ont toutes abouti.",
            ),
            radiusMeters=dict(
                NUMBER,
                nullable=True,
                multipleOf=1000,
                maximum=9000,
                description="Borne basse par tranche de 1 000 m du rayon moyen, dernière tranche jusqu’à 10 km inclus. Moyenne des offres actives par répétiteur, puis moyenne à poids égal de cinq répétiteurs distincts ou plus. Rayons absents, nuls ou supérieurs à 10 km exclus.",
            ),
            travelXof=dict(
                NUMBER,
                nullable=True,
                multipleOf=500,
                maximum=99500,
                description="Borne basse par tranche de 500 F CFA des frais moyens, dernière tranche jusqu’à 100 000 F CFA inclus. Moyenne des offres actives par répétiteur, puis moyenne à poids égal de cinq répétiteurs distincts ou plus. Frais entre 0 et 100 000 F CFA inclus, valeurs absentes exclues.",
            ),
            supply=dict(
                NUMBER,
                nullable=True,
                description="Borne inférieure du groupe de répétiteurs.",
            ),
        )
    )
    ops[route, "get"] = (
        "Carte agrégée des localités publiables, centres publics uniquement",
        None,
        obj(
            dict(
                start=dict(TEXT, format="date"),
                end=dict(TEXT, format="date"),
                asOf=STAMP,
                threshold=VERSION,
                grid=many(
                    dict(
                        many({"type": "integer"}),
                        minItems=2,
                        maxItems=2,
                        description="Longitudes et latitudes publiques en dixièmes de degré.",
                    )
                ),
                items=many(group),
            )
        ),
    )
