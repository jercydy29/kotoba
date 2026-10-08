# Workspace Instructions

- This folder is the shared Git root for the iOS app and backend. Commit related changes together here.
- For iOS app/client Swift work, use `AudioTranscriber/`.
- For server/API/backend work, use `transcriber-server/`.
- Do not edit `AudioTranscriber/server` unless explicitly requested.
- `origin` is the monorepo on GitHub (`jercydy29/kotoba`, formerly `transcriber`). The live backend (`transcriber-gamma.vercel.app`) is deployed from a Mac with the Vercel CLI, not from Git: `cd transcriber-server && npx -y vercel@latest --prod` (October 2, 2026). It uploads the local folder, so deploy from a clean checkout of the intended commit. `legacy-backend` is the original backend repository and is no longer the deploy source.

## Current visual direction

- The only current visual blueprint is `AudioTranscriber/docs/plans/notion-app-redesign-prompt.md`, adapted from the implemented iPhone Inbox design. `AudioTranscriber/design.md` is its entry point.
- Read that blueprint for visual work. It supersedes all previous Kotoba concepts and screen redesign plans. Use its neutral tokens, Inter typography, Lucide icons, shared geometry, and accessibility requirements.
- Track implementation in `AudioTranscriber/docs/plans/notion-redesign-progress.md`. The blueprint was prepared on September 28, 2026; this does not mean the Kotoba redesign is implemented or that every future session should implement it.
- Historical reviews and dictionary architecture notes preserve engineering context, not current visual authority. Do not restore retired concept assets or obsolete online dictionary flows.
