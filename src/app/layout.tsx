import type { Metadata } from "next";
import "./globals.css";
import { VILLAGE_THEME_BOOTSTRAP } from "@/lib/village-theme";
import { VillageThemeProvider } from "@/components/VillageThemeProvider";

export const metadata: Metadata = {
  title: "Little Heroes Village",
  description: "Little heroes, growing together. Manage household chores, rewards and Stars.",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" suppressHydrationWarning>
      <head><script dangerouslySetInnerHTML={{ __html: VILLAGE_THEME_BOOTSTRAP }} /></head>
      <body className="antialiased bg-village-base text-village-text min-h-screen">
        <VillageThemeProvider>{children}</VillageThemeProvider>
      </body>
    </html>
  );
}