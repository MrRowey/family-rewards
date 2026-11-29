import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const css = readFileSync(resolve(process.cwd(), "src/app/globals.css"), "utf8");

function luminance(hex: string): number {
  const channels = [0, 2, 4].map((offset) => {
    const value = parseInt(hex.slice(offset, offset + 2), 16) / 255;
    return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
}

function contrast(a: string, b: string): number {
  const x = luminance(a);
  const y = luminance(b);
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}

describe("Cosy Family palette contrast", () => {
  it("does not apply the dark fallback to an explicitly light root", () => {
    expect(css).toContain(':root:not([data-village-theme="light"]), [data-village-theme="dark"] {');
  });
  for (const mode of ["light", "dark"]) {
    it(`${mode}: text and control contrast on solid surfaces`, () => {
      const block = css.split(`[data-village-theme="${mode}"] {`)[1]?.split("}")[0] ?? "";
      const tokens = Object.fromEntries(Array.from(block.matchAll(/--village-([\w-]+): #([a-fA-F0-9]{6});/g), (match) => [match[1], match[2]]));
      for (const surface of ["base", "card", "hover"]) {
        for (const foreground of ["text", "muted", "success", "danger", "star"]) {
          expect(contrast(tokens[foreground], tokens[surface]), `${foreground}/${surface}`).toBeGreaterThanOrEqual(4.5);
        }
        for (const foreground of ["focus", "border"]) {
          expect(contrast(tokens[foreground], tokens[surface]), `${foreground}/${surface}`).toBeGreaterThanOrEqual(3);
        }
      }
      for (const background of ["primary", "primary-hover"]) {
        expect(contrast(tokens["on-primary"], tokens[background])).toBeGreaterThanOrEqual(4.5);
      }
    });
  }
});
