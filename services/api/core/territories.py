"""Une instance du pilote par ville, avec catalogue, comptes et dossiers séparés."""

from dataclasses import dataclass


@dataclass(frozen=True)
class Territory:
    name: str
    centers: dict
    communes: dict

    @property
    def first(self):
        return next(iter(self.centers))


PILOTS = {
    "abidjan": Territory(
        "Abidjan",
        {"Cocody": (-3.99, 5.35), "Angré": (-3.98, 5.401)},
        {"Cocody": "Cocody", "Angré": "Cocody"},
    ),
    # Point central indicatif du scénario local, jamais une adresse personnelle.
    "bouake": Territory(
        "Bouaké", {"Bouaké Centre": (-5.03, 7.69)}, {"Bouaké Centre": "Bouaké"}
    ),
}


def select(code, database):
    if code not in PILOTS:
        raise RuntimeError("Ville pilote inconnue.")
    if (code == "bouake") != database.startswith("minprof_bouake_"):
        raise RuntimeError("Bouaké exige une base distincte préfixée minprof_bouake_.")
    return PILOTS[code]
