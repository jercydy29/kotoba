# Paywall Redesign — Wabi-Sabi Serif

**Date:** 2026-03-22
**Status:** Approved

## Overview

Redesign the PaywallView from a generic dark-themed subscription sheet to a distinctive Wabi-Sabi serif aesthetic. The goal is visual distinctiveness, not conversion optimization — though pricing research findings are applied.

## Aesthetic Direction

- **Theme:** Japanese Wabi-Sabi — quiet, editorial, understated elegance
- **Typography:** Unified serif (Georgia / system serif) throughout. System sans-serif only for the "KOTOBA" tracking label and CTA button text.
- **Color palette:** Warm dark background (#1a1816), cream text (#e8e0d4), vermillion accent (#e8432a)
- **Texture:** Subtle noise/paper texture overlay
- **Tone:** Calm, refined, minimal — fewer UI elements, more breathing room

## Layout Structure (top to bottom)

1. **X dismiss button** — top-right, 28pt circle, white at 0.08 opacity, icon 12px semibold white at 0.4 opacity
2. **Ink brush accent** — 40px wide, 3px tall, vermillion gradient left-to-right fading to transparent
3. **"KOTOBA" label** — 11px, letter-spacing 4px, sans-serif, muted (0.35 opacity)
4. **Headline** — "Unlock the _full_ experience" — 28px serif, "full" in italic vermillion
5. **Subtitle** — "Five features. One subscription. No distractions." — 13px, muted
6. **Feature list** — 5 items, small red dots (not checkmarks), 15px serif, 0.85 opacity
   - Vocabulary extraction
   - Corrected English
   - Save favorites & words
   - All 14 input languages
   - Unlimited translations
7. **Thin divider** — 1px line at 0.07 opacity
8. **Yearly price (hero)** — "$19.99" at 32px serif + "/year" at 13px 0.3 opacity + "Just $1.67/month" at 13px 0.35 opacity
9. **CTA button** — "Continue", 16px sans-serif bold, vermillion bg, 12px corner radius, 15px vertical padding, full-width
10. **Monthly alternative** — "or $2.99/month" underlined text link, centered, 13px. Tapping triggers monthly purchase directly (no intermediate state).
11. **Restore Purchases** — 11px, very muted, sans-serif, centered

## Pricing Strategy

- **Yearly-forward:** Single hero price, no side-by-side cards
- **Per-month breakdown:** Always show "$1.67/month" on yearly
- **Monthly as secondary:** Text link only, not a competing card
- **No "Maybe Later":** X button is sufficient (5-15% conversion improvement)
- **Current prices maintained:** $2.99/mo, $19.99/yr (covers API costs with GPT-5.4 mini)

## What Changes from Current

| Element | Current | New |
|---|---|---|
| Font | System rounded (SF Pro Rounded) | Georgia serif |
| Background | Near-black (#120d0a) with radial glow | Warm dark (#1a1816) with paper texture |
| Feature markers | Rounded-rect checkmark boxes | Small red dots |
| Pricing layout | Side-by-side selectable cards | Single hero yearly price |
| Monthly option | Equal-weight card | Small text link |
| CTA text | "Subscribe" | "Continue" |
| "Maybe Later" | Present | Removed |
| Header style | Gradient "Kotoba Pro" | Separated "KOTOBA" label + serif headline |

## What Stays the Same

- Full-screen presentation (not a half-sheet)
- X dismiss button top-right
- Vermillion brand color (#e8432a)
- Same 5 features listed
- Same prices ($2.99/mo, $19.99/yr)
- Restore Purchases link at bottom
- `@AppStorage("isSubscribed")` toggle behavior

## Technical Notes

- SwiftUI implementation in `PaywallView.swift`
- Use `.font(.custom("Georgia", size: N))` for serif typography
- `selectedPlan` state can be simplified — yearly is default, monthly is a secondary action
- No new dependencies required
- Backend model already switched to GPT-5.4 mini via `OPENAI_MODEL` env var

## Sizing & Spacing

Horizontal padding: 28px. For all spacing and dimensional details not explicitly listed above, defer to the HTML mockup as source of truth. The mockup is pixel-accurate to the intended design.

## Mockup Reference

Browser mockup: `.superpowers/brainstorm/30650-1774163465/final-paywall.html`
