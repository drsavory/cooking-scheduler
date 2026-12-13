# 0035. Colour: dusk slate and apricot

- Status: Accepted
- Date: 2026-12-13

## Context

Dark mode felt oppressive. Page, cards and inputs were all near-black brown, so nothing stood off
the page; red, green and yellow glows turned to murk over it; and the main panels were a saturated
orange fading through brown into green. In both themes primary (orange-red) and error (red) were
so close that "cooking" looked like "late".

## Decision

- **One set of hues, two themes.** Blue-slate neutrals with orange as the action colour: dusk
  slate and soft apricot in the dark, near-white and a stronger orange in the light.
- **Surfaces step up from the page**: `--page`, then `base-200` (wells, inputs), then `base-100`
  (cards). Dark is a mid slate, never near-black.
- **Each colour has one job.** Primary is action and cooking; error is rose, for late and over
  capacity; warning is amber; success is green; secondary is teal, for resting and serving; info
  is blue, for the hob. Accent is only a background tint, as it is too pale for text in the light.
- **One loud panel per screen**, `.hero-panel`: next up, the cook clock and the serving time. It
  has light text in both themes and sets its own primary and warning colours.
- Background glows are faint and have their own colours (`--glow-*`), not the theme's.
- Dish and kitchen icons are a tint of a theme colour, not fixed Tailwind colours.

## Consequences

- Templates use theme colours only. The photo viewer stays black, for the photos.
- Colours are chosen so button text and `base-content/60` on page and cards reach 4.5:1.
  `base-content/50` doesn't, so keep it for labels that can be missed.
