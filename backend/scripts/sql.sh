#!/usr/bin/env bash
# Runs a SQL file against the NovaMeet Supabase project through the Management API (audit / tests).
# Usage: backend/scripts/sql.sh file.sql   (requires SUPABASE_ACCESS_TOKEN)
REF=konpsvqdyqrbmcfefabu
jq -Rs '{query: .}' < "$1" | curl -sS -X POST "https://api.supabase.com/v1/projects/$REF/database/query" \
  -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" -H "Content-Type: application/json" --data @-
