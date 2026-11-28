# Cosy Family theme foundation

R3.2 introduces opt-in semantic CSS tokens and preference helpers. Existing screens and legacy tokens are unchanged. The default preference is dark to preserve existing behaviour; light and system will be exposed only after screen migration. The preference is local to the browser, not a household database setting.

Use village-base/card/hover/border/text/muted/primary/primary-hover/on-primary/focus/success/danger/star utilities for migrated components. Set data-village-theme on a migrated container. The root palette defaults to dark for migrated components until root integration. Do not globally remap Tailwind slate or avatar palettes.

Next: integrate preference provider, system change listener and accessible selector when migrated screens are ready; verify storage failures, first paint, contrast, touch and keyboard behaviour in both modes. No database or gameplay changes.

## R3.3 shared primitives
Button, Card, StarBadge, Toast and PinPadModal use semantic colours. Existing dark screens remain dark; explicit light containers are supported but not exposed globally. Native PIN dialog handlers are unchanged. Browser visual and keyboard acceptance remains required.
