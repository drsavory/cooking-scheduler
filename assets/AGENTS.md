# Assets — frontend guidelines

Scoped rules for `assets/` (CSS, JS, vendor). These supplement the root `AGENTS.md`.

## CSS (Tailwind v4 + daisyUI)

- Tailwind v4 uses CSS-first config — **no `tailwind.config.js`**. The import syntax in `css/app.css` is:

      @import "tailwindcss" source(none);
      @source "../css";
      @source "../js";
      @source "../../lib/cooking_scheduler_web";

  **Always maintain this import syntax.** Add new `@source` paths here when creating files in new directories.
- **Never use `@apply`** in raw CSS. Write plain CSS or use Tailwind classes in templates.
- **daisyUI is for primitives only**: `btn`, `badge`, `select`, `input`, `progress`, `toast`. Build layout and anything bespoke from Tailwind classes — don't reach for further daisyUI components (cards, modals, navbars, etc.).
- Two custom themes (dusk-dark / airy-light) are defined in `app.css` via `@plugin "daisyui/packages/bundle/daisyui-theme"`. See ADR 0035. Extend these, don't add new theme blocks ad-hoc.
- The heroicons Tailwind plugin (`@plugin "../vendor/heroicons"`) makes `hero-{name}` classes available. Icon *components* in templates go through `<.icon name="hero-...">` from `core_components.ex` — never use `Heroicons` modules directly.

## JavaScript

- **Only `app.js` and `app.css` bundles are supported.** You cannot reference an external vendored `src` or `href` in layouts. Import vendor deps into `app.js` / `app.css` instead.
- **Never write inline `<script>` tags in HEEx templates.** For colocated LiveView hooks use `<script :type={Phoenix.LiveView.ColocatedHook} name=".HookName">` (name **must** start with `.`). For external hooks, define them in `assets/js/app.js` and pass to the `LiveSocket` constructor.
- Vendor files live in `assets/vendor/` (e.g. `topbar.js`, `heroicons.js`). They are imported by `app.js`, not linked directly.

## LiveView JS interop (reminders)

- Any `phx-hook="..."` element that manages its own DOM **must** also set `phx-update="ignore"` and have a unique DOM `id`.
- Use `push_event/3` server→client and `this.pushEvent`/`this.handleEvent` client↔server. Always rebind the socket on `push_event/3`.

## UI/UX

- Produce polished, modern interfaces: subtle micro-interactions (hover effects, smooth transitions), clean typography, balanced spacing, delightful loading/empty states.
- **Never** use system confirm dialogs (`data-confirm`, `window.confirm`, `alert`). Use the `<.confirm_button>` component from `core_components.ex`.
