# Study Carrel: Plan

Last updated: 2026-11-28

The proof of concept is complete and deployed (https://studycarrel.jamisbuck.org; Capistrano, see `SERVER.md`). Decisions are indexed in `DECISIONS.md`; the original build steps are in `docs/plan-history.md`.

This is an index. Read the linked file only for the work it covers.

## In progress

- **Threads** (verses that make one point, with a note on them together): [docs/plans/threads.md](docs/plans/threads.md). Six steps, each done in a clean session; its checkboxes say where it stands.

## Not scheduled

[docs/plans/later.md](docs/plans/later.md): wanted features and what was deferred from v1.

## Deploy notes

After deploying prose-by-sentence changes, run `study_carrel:load_texts`; after schema changes, `bin/rails db:migrate`.
