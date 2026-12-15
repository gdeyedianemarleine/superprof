from io import BytesIO, StringIO
from unittest.mock import patch
from zipfile import ZipFile

from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import SimpleTestCase

from . import education_data as edu


def archive(code, value="100.1", country="CIV"):
    data = BytesIO()
    with ZipFile(data, "w") as z:
        z.writestr(
            f"API_{code}_DS2_en_test.csv",
            "Data Source,World Development Indicators\n\nLast Updated Date,2024-11-01\n\n"
            "Country Name,Country Code,Indicator Name,Indicator Code,2020,2021,2022\n"
            f"Pays,{country},Indicateur,{code},51,,{value}\n",
        )
    return data.getvalue()


class EducationDataTests(SimpleTestCase):
    code = "SE.PRM.CMPT.ZS"

    def test_missing_value_and_gross_rate(self):
        item = edu.parse_archive(self.code, archive(self.code))
        self.assertEqual(
            item["history"], [dict(year=2020, value=51), dict(year=2022, value=100.1)]
        )
        self.assertEqual(item["value"], 100.1)

    def test_invalid_values_or_country(self):
        for raw in (
            archive(self.code, "NaN"),
            archive(self.code, "-1"),
            archive(self.code, country="GHA"),
        ):
            with self.assertRaises(ValueError):
                edu.parse_archive(self.code, raw)

    @patch.object(edu, "urlopen")
    @patch.object(edu, "cache")
    def test_offline_snapshot(self, cache, network):
        cache.get.side_effect = OSError()
        data = edu.overview()
        network.assert_not_called()
        self.assertFalse(data["cached"])
        self.assertEqual(data["country"], "CIV")
        self.assertEqual([x["code"] for x in data["indicators"]], list(edu.SERIES))
        for item in data["indicators"]:
            self.assertEqual(len(item["history"]), 10)
            self.assertEqual(item["history"][-1]["value"], item["value"])

    @patch.object(edu, "cache")
    def test_cache_only_after_all_downloads(self, cache):
        cache.get.return_value = None
        fixture = edu.overview()["indicators"]
        with patch.object(edu, "download", side_effect=[*fixture[:-1], TimeoutError()]):
            with self.assertRaises(CommandError):
                call_command("refresh_education")
        cache.set.assert_not_called()
        with patch.object(edu, "download", side_effect=fixture):
            call_command("refresh_education", stdout=StringIO())
        cache.set.assert_called_once()
        cache.get.return_value = cache.set.call_args.args[1]
        self.assertTrue(edu.overview()["cached"])

    @patch.object(edu, "cache")
    def test_incomplete_cache_never_hides_enrolment_series(self, cache):
        cache.get.return_value = None
        original = edu.overview()
        cache.get.return_value = dict(original, indicators=original["indicators"][:2])
        snapshot = edu.overview()
        self.assertFalse(snapshot["cached"])
        item = next(i for i in snapshot["indicators"] if i["code"] == "SE.SEC.ENRR")
        self.assertEqual(item["unit"], "%")
        self.assertEqual(item["url"], edu.PAGE.format("SE.SEC.ENRR"))
        years = {row["year"]: row["value"] for row in item["history"]}
        self.assertAlmostEqual(years[2024], 65.3065056618336)

    @patch.object(edu, "cache")
    def test_reject_regression(self, cache):
        cache.get.return_value = None
        rows = edu.overview()["indicators"]
        rows[0]["year"] -= 1
        with patch.object(edu, "download", side_effect=rows):
            with self.assertRaises(ValueError):
                edu.refresh()
        cache.set.assert_not_called()
