import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: { default: "Auto Lead Pro", template: "%s | Auto Lead Pro" },
  robots: { index: false, follow: false },
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en-IN">
      <body className="min-h-screen font-sans antialiased">{children}</body>
    </html>
  );
}
