# Kotoba

One Git repository for the iOS app and its backend. Open this folder as the workspace.

- iOS project: `AudioTranscriber/AudioTranscriber.xcodeproj`
- Backend: `transcriber-server/` (run `npm test` there)
- Legacy `AudioTranscriber/server/` is retained but is not the active backend.

Run Git commands from this folder or either project folder. Stage the specific files for each task; app and backend changes can share one commit. Existing unfinished work remains uncommitted.

## Current design blueprint

The [Notion-inspired Kotoba blueprint](AudioTranscriber/docs/plans/notion-app-redesign-prompt.md) replaces all previous visual concepts. It adapts the implemented iPhone Inbox system, including Inter typography, Lucide icons, neutral surfaces, shared components, and accessibility fixes, to Kotoba's translation and learning workflows.

The blueprint is prepared; Kotoba implementation is a future task. See [implementation progress](AudioTranscriber/docs/plans/notion-redesign-progress.md), [reference captures and code](AudioTranscriber/docs/design-reference/inbox/README.md), and [the cleanup inventory](AudioTranscriber/docs/plans/notion-design-cleanup.md).

## History and recovery

The migration commit joins both original histories without rewriting their commit IDs. Original branches, tags, and other refs are archived under `refs/legacy/app/` and `refs/legacy/backend/`; inspect them with `git for-each-ref refs/legacy` or `git show <ref>`. These refs describe the original repository layouts, before the parent folders were added.

The app's saved stashes also have refs under `refs/legacy/app/stashes/`. Complete original Git directories, including indexes, stash stacks, and reflogs, are kept in the ignored `.monorepo-backup/` folder. Keep this backup until recovery is no longer needed. Migration verification records are stored beside it.

## Publishing

The monorepo is published as `origin`, [jercydy29/kotoba](https://github.com/jercydy29/kotoba) (the original app repository, renamed from `transcriber`). `legacy-backend` keeps the original backend repository URL. The live Vercel backend still deploys from that repository; to deploy from this monorepo instead, point the Vercel project at `jercydy29/kotoba` with `transcriber-server/` as its root directory.
