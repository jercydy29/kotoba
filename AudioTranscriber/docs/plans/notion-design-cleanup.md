# Retired Kotoba design material

On September 28, 2026, the user requested replacement of all prior visual blueprints with the implemented iPhone Inbox design, adapted to Kotoba.

The authoritative replacement is [the Notion-inspired blueprint](notion-app-redesign-prompt.md). The old guide at `AudioTranscriber/design.md` is now an entry-point link to that specification. The historical UI review is preserved separately with an explicit non-authoritative status. Offline dictionary architecture is retained as technical history, while its obsolete executable implementation plan is removed.

Removed **32 old concept/blueprint files**: 23 exploration assets (20 PNG concepts, two HTML boards, and their README), plus nine superseded specifications/plans. All were tracked and unmodified before removal; their earlier versions remain available in Git history. Runtime app assets and feature/source files are not part of this deletion.

## Removed paths

- `AudioTranscriber/docs/superpowers/specs/2026-03-22-paywall-redesign-design.md`
- `AudioTranscriber/docs/superpowers/specs/2026-03-23-settings-redesign-design.md`
- `AudioTranscriber/docs/superpowers/specs/2026-03-28-jisho-vocabulary-detail-design.md`
- `AudioTranscriber/docs/superpowers/specs/2026-03-31-dictionary-design.md`
- `AudioTranscriber/docs/superpowers/specs/2026-04-02-offline-dictionary-design.md`
- `AudioTranscriber/docs/superpowers/plans/2026-03-22-paywall-redesign.md`
- `AudioTranscriber/docs/superpowers/plans/2026-03-23-settings-redesign.md`
- `AudioTranscriber/docs/superpowers/plans/2026-03-28-jisho-vocabulary-detail.md`
- `AudioTranscriber/docs/superpowers/plans/2026-04-02-offline-dictionary.md`
- `AudioTranscriber/design-explorations/README.md`
- `AudioTranscriber/design-explorations/font-pairing-manrope-inter-noto.html`
- `AudioTranscriber/design-explorations/font-pairing-manrope-inter-noto.png`
- `AudioTranscriber/design-explorations/gallery-quiet-aligned-translation.png`
- `AudioTranscriber/design-explorations/gallery-quiet-current-ux.png`
- `AudioTranscriber/design-explorations/gallery-quiet-preview.png`
- `AudioTranscriber/design-explorations/index.html`
- `AudioTranscriber/design-explorations/kotoba-redesign-translation-flow.png`
- `AudioTranscriber/design-explorations/kotoba-redesign-voice-flow.png`
- `AudioTranscriber/design-explorations/pcships-inspired-translation.png`
- `AudioTranscriber/design-explorations/translation-spacing-rounded-concept.png`
- `AudioTranscriber/design-explorations/ui-skills-01-frontend-design-typography-v2.png`
- `AudioTranscriber/design-explorations/ui-skills-01-frontend-design.png`
- `AudioTranscriber/design-explorations/ui-skills-02-apple-design.png`
- `AudioTranscriber/design-explorations/ui-skills-03-beautiful-shadows.png`
- `AudioTranscriber/design-explorations/ui-skills-04-accessibility.png`
- `AudioTranscriber/design-explorations/ui-skills-05-design-review.png`
- `AudioTranscriber/design-explorations/ui-skills-06-emil-design-eng.png`
- `AudioTranscriber/design-explorations/ui-skills-07-shadcn.png`
- `AudioTranscriber/design-explorations/ui-skills-08-adapt.png`
- `AudioTranscriber/design-explorations/ui-skills-09-better-interface.png`
- `AudioTranscriber/design-explorations/ui-skills-10-interaction-design.png`
- `AudioTranscriber/design-explorations/workspace-calm-preview.png`

## Preserved engineering context

- [Offline dictionary architecture history](../history/offline-dictionary-architecture.md): preserved schema/service context, explicitly subordinate to the current source and pinned build process.
- [Pre-redesign UI validation](../history/pre-notion-ui-review.md): preserved functional findings, previous fixes, and limitations; not a current visual specification.
- Existing data-source research, build setup, product policy, security/readiness work, dependency locks, and application/backend sources remain available.
- Existing `transcriber-server/.codex/` and `.impeccable/` untracked work remains untouched.

## New references

Three inspected runtime captures of the implemented Inbox design and a text snapshot of its shared design code are under [the reference directory](../design-reference/inbox/README.md), with SHA-256 provenance. These replace competing concepts as references; they are not generated Kotoba mockups or Kotoba validation.
