# Cosy Family theme foundation

R3.2 introduces opt-in semantic CSS tokens and preference helpers. Existing screens and legacy tokens are unchanged. The default preference is dark to preserve existing behaviour; light and system will be exposed only after screen migration. The preference is local to the browser, not a household database setting.

Use village-base/card/hover/border/text/muted/primary/primary-hover/on-primary/focus/success/danger/star utilities for migrated components. Set data-village-theme on a migrated container. The root palette defaults to dark for migrated components until root integration. Do not globally remap Tailwind slate or avatar palettes.

Next: integrate preference provider, system change listener and accessible selector when migrated screens are ready; verify storage failures, first paint, contrast, touch and keyboard behaviour in both modes. No database or gameplay changes.

## R3.3 shared primitives
Button, Card, StarBadge, Toast and PinPadModal use semantic colours. Existing dark screens remain dark; explicit light containers are supported but not exposed globally. Native PIN dialog handlers are unchanged. Browser visual and keyboard acceptance remains required.

## R3.5 accessibility baseline
Source audit: solid text/status colours meet 4.5:1 against base/card/hover; previous border tokens fell below 3:1 on some surfaces. Strengthened border colours and added CSS-derived contrast regression tests. These tests do not establish WCAG compliance for translucent backgrounds, overrides or unmigrated screens. Added OS reduced-motion handling, keypad borders and narrow-screen toast wrapping.

Manual acceptance (pending): test 360x640, 480x800, 800x1280 portrait and 1280x800 landscape CSS viewports, plus actual Neat Frame; verify no horizontal overflow, readable labels at 200% zoom, visible keyboard focus, Tab/Shift+Tab modal containment and focus restoration, numeric keypad/Enter/Escape, touch targets, long notification wrapping, large kiosk text, OS and kiosk reduced motion, logo and refresh shortcut. Repeat both themes after R4 integration. Preserve Junior/Explorer/Teen layouts and avatar palettes. Do not mark visual acceptance complete based on CI alone.

## R4.4 root integration
Parent Settings > Appearance applies Light, Dark or System immediately to the current browser. The default remains Dark. A static head bootstrap resolves the stored preference before body rendering; the root provider listens for OS and cross-tab storage changes. No household data or avatar theme is modified. Restricted storage falls back to Dark on reload; current-session changes remain usable. Test refresh, browser restart, navigation, cross-tab changes, OS changes in System mode and explicit preference immunity. First-paint and visual acceptance require a real browser.

## 26.12.0 acceptance sequencing
Manual acceptance is consolidated in R7 after R1–R6 development. Automated CI remains mandatory at each stage. No manual gate is waived for release.
