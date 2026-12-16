#!/bin/bash
set -uo pipefail
JOB="$1" python3 - <<'PY'
import asyncio, json, os, sys, time
import aiohttp
sys.path.insert(0, 'scripts/smartling')
from localization_tool import SmartlingClient, get_credentials

JOB = os.environ["JOB"]
STAMP = 'ios-winback-' + time.strftime('%m%d-%H%M%S')
CATALOG = 'iOS/DuckDuckGo/UserInterfaceResources/Localizable.xcstrings'
KEYS = {'win-back.campaign.subscription.settings.menu.subtitle':
            ['bg', 'el', 'es', 'fi', 'fr', 'hr', 'lt', 'pt', 'ru', 'sl', 'sv', 'tr'],
        'win-back.campaign.subscription.settings.page.resubscribe.subtitle': ['ru']}


def esc(s):
    return s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')


def strings_file(values):
    return ''.join(f'"{esc(k)}" = "{esc(v)}";\n' for k, v in values.items()).encode()


def form(fields, name, content):
    f = aiohttp.FormData()
    for k, v in fields.items():
        f.add_field(k, v)
    f.add_field('file', content, filename=name)
    return f


async def call(make):
    for attempt in range(10):
        try:
            result = await make()
            await asyncio.sleep(1.2)
            return result
        except RuntimeError as error:
            if '429' not in str(error) or attempt == 9:
                raise
            await asyncio.sleep(min(60, 5 * 2 ** attempt))


async def smartling_values(c, uri, smartling):
    data = json.loads(await call(lambda: c.download_file(uri, smartling)))
    out = {}
    for key in KEYS:
        loc = data['strings'].get(key, {}).get('localizations', {})
        unit = (loc.get(smartling) or loc.get(smartling.split('-')[0]) or {}).get('stringUnit', {})
        out[key] = unit.get('value')
    return out


async def main():
    catalog = json.load(open(CATALOG))['strings']
    async with SmartlingClient(get_credentials(None)) as c:
        pid = c.creds.project_id
        locales = {}
        for smartling in await call(lambda: c.get_project_locales()):
            locales[{'no': 'nb'}.get(smartling.split('-')[0], smartling.split('-')[0])] = smartling
        job_uri = next(u for u in await call(lambda: c.get_job_files(JOB)) if u.endswith(CATALOG.replace('/', '~')))
        english = {k: catalog[k]['localizations']['en']['stringUnit']['value'] for k in KEYS}
        uri = f"pau/seed/{STAMP}/winback.strings"
        await call(lambda: c._request('POST', f'/files-api/v2/projects/{pid}/file',
                                      data=form({'fileUri': uri, 'fileType': 'ios'}, 'en.strings', strings_file(english))))
        await asyncio.sleep(45)
        wanted = sorted({l for ls in KEYS.values() for l in ls})
        for loc in wanted:
            smartling = locales[loc]
            values = {k: catalog[k]['localizations'][loc]['stringUnit']['value'] for k, ls in KEYS.items() if loc in ls}
            print("BEFORE", smartling, json.dumps(await smartling_values(c, job_uri, smartling), ensure_ascii=False))
            data = await call(lambda: c._request(
                'POST', f'/files-api/v2/projects/{pid}/locales/{smartling}/file/import',
                data=form({'fileUri': uri, 'fileType': 'ios', 'translationState': 'PUBLISHED', 'overwrite': 'true'},
                          f'{loc}.strings', strings_file(values))))
            r = data.get('response', {}).get('data', {})
            errors = r.get('translationImportErrors') or []
            print("IMPORT", smartling, "strings", r.get('stringCount'), "errors", len(errors))
            for err in errors:
                print("  error", json.dumps(err, ensure_ascii=False)[:500])
        await asyncio.sleep(30)
        for loc in wanted:
            print("AFTER", locales[loc], json.dumps(await smartling_values(c, job_uri, locales[loc]), ensure_ascii=False))

asyncio.run(main())
PY
echo done > status_message.txt
