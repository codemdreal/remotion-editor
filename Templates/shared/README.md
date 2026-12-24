# Shared template files

Canonical copies of files shared by both templates: `PlayerHost.tsx`,
`types.ts`, `DraggableElement.tsx`, `package-lock.json`.

Edit here, then run `scripts/sync-shared-template-files.sh` from the repo
root to copy them into `BlankVideoTemplate` and `SaasPromoTemplate`.
Each template keeps its own copy so a template folder stays self-contained
when copied into a new project.
