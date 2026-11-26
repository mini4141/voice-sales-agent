#!/bin/sh
# Replace placeholders so the same image works locally and behind the ALB.
set -e
: "${PUBLIC_BASE:=http://localhost:8088}"
: "${API_BASE:=http://localhost:3101}"
: "${WIDGET_SRC:=http://localhost:8088/widget.js}"
find /usr/share/nginx/html -name '*.html' | while read -r f; do
  sed -i "s|__PUBLIC_BASE__|$PUBLIC_BASE|g; s|__API_BASE__|$API_BASE|g; s|__WIDGET_SRC__|$WIDGET_SRC|g" "$f"
done
exec nginx -g 'daemon off;'
