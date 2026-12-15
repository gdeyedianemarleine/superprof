"""Une instance du pilote par ville, avec catalogue, comptes et dossiers séparés."""

import re
from dataclasses import dataclass
from .gazetteer import catalog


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
    # Ne jamais partager une base avec une ville dont le nom serait homonyme.
    reserved = database.startswith(("minprof_bouake_", "minprof_ci"))
    if code == "abidjan" and not reserved:
        return PILOTS[code]
    if code == "bouake" and database.startswith("minprof_bouake_"):
        return PILOTS[code]
    if re.fullmatch(r"ci[o]?[1-9][0-9]{0,17}", code):
        if re.fullmatch(f"minprof_{code}_[a-z0-9_]+", database):
            identifier = -int(code[3:]) if code.startswith("cio") else int(code[2:])
            place = catalog()[0].get(identifier)
            if place:
                name = place["name"]
                return Territory(
                    name, {name: (place["lon"], place["lat"])}, {name: name}
                )
    raise RuntimeError("Ville inconnue ou base dédiée incorrecte pour cette ville.")
