#!/bin/bash
set -uo pipefail
JOB="$1" python3 - <<'PY'
import asyncio, json, os, sys
sys.path.insert(0, 'scripts/smartling')
from localization_tool import SmartlingClient, get_credentials, wait_for_estimate

JOB = os.environ["JOB"]
HIDE = ('price', 'cost', 'rate', 'amount', 'currency', 'fee')


def scrub(value):
    if isinstance(value, dict):
        return {k: scrub(v) for k, v in value.items() if not any(h in k.lower() for h in HIDE)}
    if isinstance(value, list):
        return [scrub(v) for v in value]
    return value


async def main():
    async with SmartlingClient(get_credentials(None)) as c:
        pid = c.creds.project_id
        job = await c._request('GET', f'/jobs-api/v3/projects/{pid}/jobs/{JOB}')
        d = job['response']['data']
        print("JOB", {k: d.get(k) for k in ('jobName', 'jobStatus', 'createdDate', 'targetLocaleIds')})
        progress = await c._request('GET', f'/jobs-api/v3/projects/{pid}/jobs/{JOB}/progress')
        print("PROGRESS", json.dumps(progress.get('response', {}).get('data'))[:6000])
        for content_type in ('UNAUTHORIZED', 'ALL_CONTENT'):
            try:
                data = await c._request('POST', f'/estimates-api/v2/projects/{pid}/jobs/{JOB}/reports/cost', json={'contentType': content_type})
                report = await wait_for_estimate(c, data['response']['data']['reportUid'], asyncio.sleep)
                print("ESTIMATE", content_type, json.dumps(scrub(report))[:8000])
            except Exception as error:
                print("ESTIMATE_ERROR", content_type, error)
        try:
            data = await c._request('POST', f'/estimates-api/v2/projects/{pid}/jobs/{JOB}/reports/fuzzy', json={'contentType': 'UNAUTHORIZED'})
            report = await wait_for_estimate(c, data['response']['data']['reportUid'], asyncio.sleep)
            print("FUZZY", json.dumps(scrub(report))[:8000])
        except Exception as error:
            print("FUZZY_ERROR", error)

asyncio.run(main())
PY
echo done > status_message.txt
