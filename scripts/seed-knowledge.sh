#!/usr/bin/env bash
# Loads the starter knowledge articles (NB3-14) from data/seed/knowledge-articles.json
# into an org and publishes them. Articles whose URL Name already exists are skipped,
# so the script can be run again without creating duplicates.
#
# Usage: scripts/seed-knowledge.sh --target-org <alias>
# Needs: Salesforce CLI (sf), python3, and a user with the Knowledge User flag and
# the Knowledge_Manager permission set (or System Administrator).
set -euo pipefail

TARGET_ORG=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --target-org) TARGET_ORG="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done
if [[ -z "$TARGET_ORG" ]]; then
    echo "Usage: $0 --target-org <alias>" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APEX_FILE="$(mktemp --suffix=.apex)"
trap 'rm -f "$APEX_FILE"' EXIT

# Build anonymous Apex that creates and publishes the missing articles.
python3 - "$ROOT/data/seed/knowledge-articles.json" > "$APEX_FILE" <<'PY'
import json, sys

def apex_string(value):
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'").replace("\n", "\\n") + "'"

articles = json.load(open(sys.argv[1]))
print("Map<String, Id> recordTypes = new Map<String, Id>();")
print("for (RecordType rt : [SELECT Id, DeveloperName FROM RecordType WHERE SobjectType = 'Knowledge__kav']) {")
print("    recordTypes.put(rt.DeveloperName, rt.Id);")
print("}")
print("Set<String> existing = new Set<String>();")
print("for (Knowledge__kav k : [SELECT UrlName FROM Knowledge__kav WHERE Language = 'en_US']) {")
print("    existing.add(k.UrlName);")
print("}")
print("List<Knowledge__kav> drafts = new List<Knowledge__kav>();")
for a in articles:
    print("if (!existing.contains(%s)) {" % apex_string(a["urlName"]))
    print("    drafts.add(new Knowledge__kav(Language = 'en_US', UrlName = %s, Title = %s, Summary = %s, Answer__c = %s, Category__c = %s, RecordTypeId = recordTypes.get(%s)));"
          % (apex_string(a["urlName"]), apex_string(a["title"]), apex_string(a["summary"]),
             apex_string(a["answer"]), apex_string(a["category"]), apex_string(a["recordType"])))
    print("}")
print("insert drafts;")
print("for (Knowledge__kav k : [SELECT KnowledgeArticleId FROM Knowledge__kav WHERE Id IN :drafts]) {")
print("    KbManagement.PublishingService.publishArticle(k.KnowledgeArticleId, true);")
print("}")
print("System.debug('SEED created and published ' + drafts.size() + ' articles, skipped ' + existing.size() + ' existing');")
PY

sf apex run --target-org "$TARGET_ORG" --file "$APEX_FILE" --json |
    python3 -c "
import json, sys
result = json.load(sys.stdin)['result']
if not result['success']:
    print('Failed:', result.get('compileProblem') or result.get('exceptionMessage'))
    sys.exit(1)
for line in result['logs'].splitlines():
    if 'SEED' in line and 'USER_DEBUG' in line:
        print(line.split('|DEBUG|')[-1])
"
