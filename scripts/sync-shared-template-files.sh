#!/bin/sh
# Canonical shared template files live in Templates/shared/.
# Run this after editing any of them to copy into both templates.
set -eu
cd "$(dirname "$0")/.."
for tpl in BlankVideoTemplate SaasPromoTemplate; do
  cp Templates/shared/PlayerHost.tsx "Templates/$tpl/src/PlayerHost.tsx"
  cp Templates/shared/types.ts "Templates/$tpl/src/types.ts"
  cp Templates/shared/DraggableElement.tsx "Templates/$tpl/src/components/DraggableElement.tsx"
  cp Templates/shared/package-lock.json "Templates/$tpl/package-lock.json"
done
echo "Shared template files synced."
