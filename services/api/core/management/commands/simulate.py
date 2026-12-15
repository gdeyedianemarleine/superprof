from django.contrib.gis.geos import GEOSGeometry
import time
from django.core.management.base import BaseCommand
from core.geo import *
from django.db import connection, transaction


@transaction.atomic
def tick(first):
    require(settings.TESTING)
    t = now()
    for i, m in [(1, 850), (5, 1600), (6, 400)]:
        u = Account.objects.select_for_update().get(
            phone="+225070000000" + str(i), fixture=True
        )
        if (
            not u.active
            or not u.approved
            or not u.consent_set.filter(purpose="gps").latest("created").granted
        ):
            continue
        p = Presence.objects.filter(tutor=u).first()
        token = digest("bot" + str(i))
        if p and p.session.digest != token:
            continue
        if not p and i == 1 and not first:
            continue
        session, _ = Session.objects.update_or_create(
            digest=token, defaults=dict(owner=u, role="teacher", expires=t + mins(60))
        )
        if not p:
            p = Presence(tutor=u, session=session)
        with connection.cursor() as c:
            c.execute(
                "SELECT ST_AsText(ST_Project(ST_SetSRID(ST_Point(%s,%s),4326)::geography,%s,0))",
                [*settings.CITY.centers[settings.CITY.first], m],
            )
            p.point = GEOSGeometry(c.fetchone()[0])
        p.seq += 1
        p.measured = t
        p.accuracy = 10
        p.end = t + mins(60)
        p.expires = t + sec(90)
        p.save()
        if i == 6 and u.calendar.get(t.date().isoformat()) != []:
            cal = u.calendar
            cal[t.date().isoformat()] = []
            u.calendar = cal
            u.calendar_version += 1
            u.save(update_fields=["calendar", "calendar_version"])


class Command(BaseCommand):
    def handle(self, **kwargs):
        require(settings.TESTING)
        first = True
        while True:
            tick(first)
            first = False
            time.sleep(30)
