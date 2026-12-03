#!/bin/bash
set -euo pipefail

webinf=/usr/local/tomcat/webapps/ROOT/WEB-INF

set_line() {
  local file="$1" line="$2"
  grep -qxF "$line" "$file" || echo "$line" >> "$file"
}

set_line "$webinf/xwiki.cfg" "xwiki.superadminpassword=${XWIKI_SUPERADMIN_PASSWORD}"
set_line "$webinf/xwiki.properties" "distribution.automaticStartOnMainWiki=false"
set_line "$webinf/xwiki.properties" "distribution.automaticStartOnWiki=false"
set_line "$webinf/xwiki.properties" "extension.repositories=inhouse:maven:file:///maven-repo"
set_line "$webinf/xwiki.properties" "extension.repositories=maven-xwiki:maven:https://nexus.xwiki.org/nexus/content/groups/public"
set_line "$webinf/xwiki.properties" "extension.repositories=extensions.xwiki.org:xwiki:https://extensions.xwiki.org/xwiki/rest/"

exec /usr/local/bin/docker-entrypoint.sh "$@"
