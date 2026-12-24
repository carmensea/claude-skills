---
name: ada-compliance
description: Use whenever building, changing, designing or reviewing anything people see or operate, such as a website, web app, mobile screen, component, form, email, chart, slide deck or PDF, even when nobody mentions accessibility. Also use for "ADA", "WCAG", "a11y", "Section 508", "screen reader", "keyboard access", "contrast", or an accessibility audit or fix. Sets WCAG 2.2 AA as the default bar and says how to build to it and prove it.
argument-hint: [audit <url or path> | fix <url or path>]
---

# ADA compliance

Accessibility is part of "done" for every interface, not a later pass. The bar is **WCAG 2.2 level AA**.

Be accurate about the law. The ADA itself sets no technical standard for private businesses; WCAG AA is the measure courts, settlements and regulators usually look to, and the US rule for state and local government sites (ADA Title II) names WCAG 2.1 AA. Meeting 2.2 AA covers 2.1 AA. Never say a site is "certified", "guaranteed" or "lawsuit-proof". Say what was tested and what still needs a person.

## While building

Plan these from the start, because they are expensive to add later. When another agent or tool writes the code, copy the relevant points into its brief: it may not see this skill.

1. **Use native elements.** `button`, `a`, `input`, `select`, `dialog`, `table`. Reach for ARIA only when HTML has no equivalent, and then follow the whole ARIA Authoring Practices pattern, keyboard included. Half a pattern is worse than none.
2. **Structure.** One `main`, one `h1` per screen, headings in order, a specific page title, `lang` set, a skip link when there is repeated navigation.
3. **Keyboard.** Everything works without a mouse, in a sensible order, with no traps. Escape closes popups and focus goes back to what opened them. In single-page apps, move focus to the new screen's heading and update the title.
4. **Focus is visible.** Never `outline: none` without a replacement. The ring has 3:1 contrast and isn't hidden under sticky bars.
5. **Contrast.** Text 4.5:1 (large text 3:1). Icons, control edges, states and chart marks 3:1. Compute it for every theme and accent, against the background really behind it. Watch faint labels, placeholders, text with opacity, and text over images.
6. **Never colour alone.** Errors, selected states, chart series and calendar days also get text, shape or an icon.
7. **Names and values.** Every control has an accessible name that contains its visible label. Custom sliders, tabs and toggles expose role, state and value. Useful images get alt text; decorative ones get `alt=""` or `aria-hidden`.
8. **Zoom and reflow.** Never block zoom. At 320 CSS px wide and at 400% zoom everything is reachable, with no sideways scrolling and nothing trapped under pinned bars. Increased text spacing loses nothing.
9. **Touch and pointer.** Targets at least 24x24 px, preferably 44x44. Anything done by dragging or swiping also has a tap and a keyboard way.
10. **Forms.** Visible labels, instructions before the field, errors in text next to the field and announced, correct `autocomplete`, no repeated entry, paste allowed in passwords and codes.
11. **Motion, sound and time.** Honour `prefers-reduced-motion`. Moving content can be paused. Sound can be turned off, and nothing depends on hearing. Video has captions. Time limits can be extended.
12. **Announcements.** Results that appear without a page change use a small polite live region that exists before the text changes. Don't announce countdowns or every keystroke.

Native mobile: set accessibility label, role, state and actions; support Dynamic Type or font scaling, VoiceOver and TalkBack, and Reduce Motion.

Documents and slides: real headings and lists, alt text, table headers, a sensible reading order, and tagged PDFs.

## Prove it

Automated tools find only part of the problems, so do all four:

1. **Scan** every screen and state with axe-core (WCAG 2.0, 2.1 and 2.2 A and AA tags): menus open, errors showing, empty and finished states, each theme, phone and desktop. Read the "incomplete" results too; that is where text over gradients hides.
2. **Drive it with the keyboard only**, start to finish, and check focus is visible and never lost.
3. **Stress the layout:** 320 px wide, 400% zoom, text spacing, reduced motion, forced colours.
4. **Read the accessibility tree** for each custom control: name, role, state and value, before and after using it.

Fix what fails, rescan, and add checks to the project's own tests when it has a suite. Never use an accessibility overlay or widget instead of fixing the page.

## Report

Keep it short: what was tested, how many failures before and after, what is left, and what needs a person. A real screen reader (VoiceOver, NVDA or TalkBack) can't be replaced by a scan, so say plainly when nobody has tried one.

For an audit, rank by who is blocked: can't use it at all, hard to use, then polish. Give the WCAG number, where it is, and the fix. Change nothing unless asked to fix.
