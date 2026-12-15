"""Run with python3 -m unittest infra.test_seo_public. No requests to production."""

import json
import re
import unittest
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from urllib.parse import urlsplit

from infra.seo_public import ROOT, SITE, WEB, files

PUBLIC = {'/', '/a-propos', '/recherche-publique', '/contact'}
CONFIG = json.loads((ROOT / 'vercel.json').read_text())


class Page(HTMLParser):
    def __init__(self, name):
        super().__init__()
        self.tags = []
        self.source = (WEB / name).read_text()
        self.feed(self.source)

    def handle_starttag(self, tag, attrs):
        self.tags.append((tag, dict(attrs)))

    def values(self, kind, attr, **expected):
        return [attrs[attr] for tag, attrs in self.tags
                if tag == kind and attr in attrs and expected.items() <= attrs.items()]


def route(path):
    return next((rule['destination'] for rule in CONFIG['rewrites']
                 if re.fullmatch(rule['source'], path)), path)


def noindex(path, *, host='superprof-apps.vercel.app', keys=()):
    def matches(condition):
        return (condition['type'] == 'host' and condition['value'] == host
                or condition['type'] == 'query' and condition['key'] in keys)

    return any(
        re.fullmatch(rule['source'], path)
        and all(map(matches, rule.get('has', [])))
        and not any(map(matches, rule.get('missing', [])))
        and any(item['key'] == 'X-Robots-Tag' and 'noindex' in item['value']
                for item in rule['headers'])
        for rule in CONFIG['headers']
    )


class PublicSEO(unittest.TestCase):
    def test_generated_files_and_both_vercel_roots_agree(self):
        for name, content in files():
            self.assertEqual((WEB / name).read_text(), content, name)
        nested = json.loads((ROOT / 'apps/vercel.json').read_text())
        for key in ('headers', 'rewrites'):
            self.assertEqual(CONFIG[key], nested[key])

    def test_only_public_pages_in_sitemap_and_link_graph(self):
        self.assertIn(SITE[8:], (ROOT / 'apps/build-web.mjs').read_text())
        routes = (WEB.parent / 'lib/features/account/destinations.dart').read_text()
        sitemap = ET.parse(WEB / 'sitemap.xml')
        locations = [e.text for e in sitemap.findall('.//{*}loc')]
        self.assertCountEqual(locations, [SITE + path for path in PUBLIC])
        rules = (WEB / 'robots.txt').read_text().splitlines()
        self.assertIn('Disallow: /', rules)
        self.assertIn('Sitemap: ' + SITE + '/sitemap.xml', rules)
        paths = {rule[7:] for rule in rules if rule.startswith('Allow: ')}
        self.assertEqual({p for p in paths if '.' not in p},
                         {p + '$' for p in PUBLIC} | {'/assets/', '/icons/', '/canvaskit/'})
        for path in PUBLIC:
            self.assertIn("'" + path + "'", routes)
            self.assertFalse(noindex(path))
            self.assertCountEqual(Page(route(path)[1:]).values('a', 'href'), PUBLIC - {path})

    def test_html_works_before_flutter_and_shares_only_generic_content(self):
        titles = set()
        for path in PUBLIC:
            page = Page(route(path)[1:])
            self.assertEqual(page.values('link', 'href', rel='canonical'), [SITE + path])
            self.assertEqual(page.values('meta', 'content', property='og:url'), [SITE + path])
            self.assertEqual(page.values('meta', 'content', name='referrer'), ['no-referrer'])
            self.assertEqual(page.values('script', 'src'), ['flutter_bootstrap.js'])
            self.assertIn('flutter-first-frame', page.source)
            self.assertEqual(page.source.count('<h1>'), 1)
            self.assertEqual(page.source.count('<p>'), 2)
            titles.update(page.values('meta', 'content', property='og:title'))
            image, = page.values('meta', 'content', property='og:image')
            self.assertEqual(image, SITE + '/seo/partage.png')
            self.assertTrue((WEB / urlsplit(image).path[1:]).is_file())
            structured = json.loads(re.search(
                r'<script type="application/ld\+json">(.+?)</script>', page.source
            ).group(1))
            self.assertEqual(structured['url'], SITE + path)
            self.assertEqual(page.values('meta', 'content', name='description'),
                             [structured['description']])
            self.assertEqual(page.values('meta', 'content', property='og:description'),
                             [structured['description']])
        self.assertEqual(len(titles), len(PUBLIC))

    def test_sensitive_links_and_unlisted_pages_use_private_shell(self):
        for path in ('/admin/finances', '/parent/enfants', '/repetiteur/agenda',
                     '/support', '/verification', '/profil-public-repetiteur',
                     '/article', '/blog', '/inscription', '/connexion', '/verification-otp',
                     '/erreur-404', '/inconnu'):
            self.assertTrue(noindex(path), path)
            self.assertEqual(route(path), '/seo/prive.html', path)
        page = Page('seo/prive.html')
        self.assertEqual(page.values('meta', 'content', name='robots'),
                         ['noindex, nofollow, nosnippet'])
        self.assertFalse(page.values('link', 'href', rel='canonical'))
        self.assertNotIn('og:', page.source)
        self.assertNotIn('ld+json', page.source)
        self.assertEqual(page.values('script', 'src'), ['flutter_bootstrap.js'])

    def test_api_assets_queries_and_preview_hosts(self):
        for path in ('/api/v1/me', '/api/v1/public/tutor', '/events'):
            self.assertTrue(noindex(path))
            self.assertEqual(route(path), '/api/index')
        for path in ('/main.dart.js', '/robots.txt', '/sitemap.xml', '/seo/partage.png'):
            self.assertEqual(route(path), path)
        for path in PUBLIC:
            self.assertTrue(noindex(path, host='preview.invalid'))
            for key in ('fiche', 'token', 'key'):
                self.assertTrue(noindex(path, keys=[key]))
            self.assertTrue(noindex(route(path)))
