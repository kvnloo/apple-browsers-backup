#!/bin/bash
set -uo pipefail
JOB="$1" python3 - <<'PY'
import asyncio, os, sys
from collections import Counter
sys.path.insert(0, 'scripts/smartling')
from localization_tool import SmartlingClient, get_credentials, wait_for_estimate

JOB = os.environ["JOB"]


async def main():
    async with SmartlingClient(get_credentials(None)) as c:
        pid = c.creds.project_id
        await asyncio.sleep(90)
        progress = await c._request('GET', f'/jobs-api/v3/projects/{pid}/jobs/{JOB}/progress')
        for item in (progress.get('response', {}).get('data') or {}).get('contentProgressReport', []):
            if item['targetLocaleId'] in ('de-DE', 'ja-JP'):
                print("PROGRESS", item['targetLocaleId'], item.get('summaryReport'))
        data = await c._request('POST', f'/estimates-api/v2/projects/{pid}/jobs/{JOB}/reports/cost', json={'contentType': 'UNAUTHORIZED'})
        report = await wait_for_estimate(c, data['response']['data']['reportUid'], asyncio.sleep)
        print("ESTIMATE", {k: report.get(k) for k in ('totalStrings', 'totalWordCount', 'totalWeightedWordCount', 'warnings', 'errors')})
        tiers = Counter()
        for locale in report.get('localeEstimates', []):
            step = locale['workflowEstimates'][0]['workflowStepEstimates'][0]
            for tier in step['fuzzyMatchTiers']:
                tiers[(tier['matchTypeCode'], tier['threshold'], 'strings')] += tier['stringsCount']
                tiers[(tier['matchTypeCode'], tier['threshold'], 'words')] += tier['wordCount']
                tiers[(tier['matchTypeCode'], tier['threshold'], 'weighted')] += tier['weightedWordCount']
            print("LOCALE", locale['localeId'], locale['totalWordCount'], locale['totalWeightedWordCount'])
        for key in sorted(tiers):
            print("TIER", key, tiers[key])

asyncio.run(main())
PY
echo done > status_message.txt
