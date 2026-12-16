#!/bin/bash
set -uo pipefail
git fetch --quiet origin 7f4e6331fa1f4235bc5b8cf0da794df9e27a2b18 || exit 1
git checkout FETCH_HEAD -- iOS scripts/smartling/string_catalogs.py || exit 1
python3 scripts/smartling/string_catalogs.py export --platform iOS --out-dir reupload || exit 1
JOB="$1" python3 - <<'PY'
import asyncio, os, sys
from pathlib import Path
sys.path.insert(0, 'scripts/smartling')
from localization_tool import SmartlingClient, get_credentials

JOB = os.environ["JOB"]
EXPORTED = {p.name: p for p in Path('reupload').glob('*.xcstrings')}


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


async def report(c, label, uris):
    progress = await call(lambda: c._request('GET', f'/jobs-api/v3/projects/{c.creds.project_id}/jobs/{JOB}/progress'))
    data = progress.get('response', {}).get('data') or {}
    print(f"\n{label} job progress: totalWordCount={data.get('totalWordCount')} percentComplete={data.get('percentComplete')}")
    for uri in uris:
        status = await call(lambda: c.get_file_status(uri))
        items = status.get('items', [])
        de = next((i for i in items if i['localeId'] == 'de-DE'), {})
        print(f"  {label} {uri.rsplit('/', 1)[-1]} total={status.get('totalStringCount')} de-DE completed={de.get('completedStringCount')} excluded={de.get('excludedStringCount')}")


async def main():
    async with SmartlingClient(get_credentials(None)) as c:
        pid = c.creds.project_id
        uris = await call(lambda: c.get_job_files(JOB))
        print("Job files:", len(uris), "Exported:", len(EXPORTED))
        await report(c, "BEFORE", uris)
        for uri in uris:
            name = uri.rsplit('/', 1)[-1]
            path = EXPORTED.get(name)
            if path:
                result = await call(lambda: c.upload_file(path, uri))
                print("UPLOADED", name, {k: result.get('data', {}).get(k) for k in ('overWritten', 'stringCount', 'wordCount')})
            else:
                await call(lambda: c._request('POST', f'/jobs-api/v3/projects/{pid}/jobs/{JOB}/file/remove', json={'fileUri': uri}))
                print("REMOVED_FROM_JOB", name)
        for name in sorted(set(EXPORTED) - {u.rsplit('/', 1)[-1] for u in uris}):
            print("EXPORTED_NOT_IN_JOB", name)
        await asyncio.sleep(60)
        remaining = await call(lambda: c.get_job_files(JOB))
        await report(c, "AFTER", remaining)

asyncio.run(main())
PY
echo done > status_message.txt
