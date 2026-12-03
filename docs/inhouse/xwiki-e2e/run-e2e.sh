#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

: "${PM_MAVEN_REPO:?set PM_MAVEN_REPO to the Maven repository holding project-management 1.5.2-inhouse.1}"
xwiki=http://localhost:8081
openproject=http://localhost:8082
superadmin="superadmin:${XWIKI_SUPERADMIN_PASSWORD:-superadmin-e2e}"
alice_password=${XWIKI_USER_PASSWORD:-alice-e2e-password}
client_secret=openproject-e2e-secret-0123456789
connector_version=1.5.2-inhouse.1

if [ ! -f .env ]; then
  printf 'PM_MAVEN_REPO=%s\nSECRET_KEY_BASE=%s\n' "$PM_MAVEN_REPO" "$(openssl rand -hex 64)" > .env
fi

wait_for() {
  local url="$1"
  for _ in $(seq 1 90); do
    [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$url")" = 200 ] && return 0
    sleep 10
  done
  echo "timed out waiting for $url" >&2
  return 1
}

put_script_page() {
  local name="$1" file="$2"
  python3 -c 'import json,sys; print(json.dumps({"title": sys.argv[1], "syntax": "xwiki/2.1", "content": open(sys.argv[2]).read()}))' "$name" "$file" |
    curl -sf -u "$superadmin" -X PUT -H "Content-Type: application/json" --data @- \
      "$xwiki/rest/wikis/xwiki/spaces/Inhouse/pages/$name" -o /dev/null
}

run_script_page() {
  local name="$1"
  shift
  curl -sf -u "$superadmin" -G "$xwiki/bin/get/Inhouse/$name" --data-urlencode outputSyntax=plain "$@" | grep -v '^\s*$'
}

install_extension() {
  local result
  result="$(run_script_page Install --data-urlencode "id=$1" --data-urlencode "version=$2")"
  echo "$result" | grep -v 'Could not validate integrity'
  echo "$result" | grep -q '^state=FINISHED' || { echo "install of $1 failed" >&2; return 1; }
}

wait_until_resolvable() {
  local doc_ref="$1" id
  for _ in $(seq 1 30); do
    id=$(curl -s -u "$superadmin" -H "Accept: application/json" -G "$xwiki/rest/openproject/documents" \
      --data-urlencode "docRef=$doc_ref" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id", ""))' 2>/dev/null || true)
    if [ -n "$id" ] && [ "$(curl -s -u "$superadmin" -o /dev/null -w '%{http_code}' "$xwiki/rest/openproject/documents/$id")" = 200 ]; then
      echo "$doc_ref resolvable as $id"
      return 0
    fi
    sleep 2
  done
  echo "$doc_ref never became resolvable" >&2
  return 1
}

put_sample_page() {
  local wiki="$1" space="$2" title="$3"
  curl -sf -u "$superadmin" -X PUT -H "Content-Type: application/json" \
    --data "{\"title\": \"$title\", \"syntax\": \"xwiki/2.1\", \"content\": \"Searchable e2e content: $title.\"}" \
    "$xwiki/rest/wikis/$wiki/spaces/$space/pages/WebHome" -o /dev/null
}

echo "== start stack"
docker compose up -d
wait_for "$xwiki/rest/"
wait_for "$openproject/api/v3/configuration"

echo "== XWiki: extensions, subwikis, user, OIDC client, bearer-token auth"
put_script_page Install install-page.xwiki
put_script_page Setup setup-page.xwiki
put_script_page Backlink backlink-page.xwiki
install_extension org.xwiki.contrib.oidc:oidc-provider 2.31.0
install_extension com.xwiki.projectmanagement:project-management-openproject-api "$connector_version"
run_script_page Setup \
  --data-urlencode user=alice --data-urlencode "password=$alice_password" \
  --data-urlencode clientId=openproject --data-urlencode "clientSecret=$client_secret" \
  --data-urlencode "redirectUri=$openproject/oauth_clients/openproject/callback"
put_sample_page teama Alpha "Alpha design notes"
put_sample_page teamb Runbook "Bravo operations runbook"
wait_until_resolvable teama:Alpha.WebHome
wait_until_resolvable teamb:Runbook.WebHome

echo "== OpenProject: connect admin to XWiki as alice (browser OAuth)"
mkdir -p shots && chmod 777 shots
docker compose --profile e2e run --rm e2e

echo "== XWiki: page in teamb that links a work package back"
work_package_id=$(docker compose exec -T openproject bash -lc \
  "cd /app && bundle exec rails runner 'puts WorkPackage.visible(User.find_by!(login: \"admin\")).order(:id).first.id'" 2>/dev/null | tail -1)
instance=$(docker compose exec -T openproject bash -lc \
  "cd /app && bundle exec rails runner 'puts Setting.installation_uuid'" 2>/dev/null | tail -1)
run_script_page Backlink --data-urlencode wiki=teamb --data-urlencode "workPackage=$work_package_id" --data-urlencode "instance=$instance"
wait_until_resolvable teamb:Backlinks.WebHome
echo "XWiki links to work package $work_package_id without the instance filter:"
curl -s -u "$superadmin" -H "Accept: application/json" "$xwiki/rest/openproject/links/workPackages/$work_package_id" | head -c 400
echo

echo "== OpenProject: browse, search, create, link and backlinks for work package $work_package_id"
docker compose cp e2e-check.rb openproject:/tmp/e2e-check.rb > /dev/null
docker compose exec -T -e "WORK_PACKAGE_ID=$work_package_id" openproject bash -lc \
  'cd /app && bundle exec rails runner /tmp/e2e-check.rb' 2>&1 | grep -vE '^W, |INFO --'
