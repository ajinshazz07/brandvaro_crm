import type { Metadata } from "next";
import "./globals.css";
import { Geist } from "next/font/google";
import { cn } from "@/lib/utils";

const geist = Geist({subsets:['latin'],variable:'--font-sans'});

export const metadata: Metadata = {
  title: { default: "Auto Lead Pro", template: "%s | Auto Lead Pro" },
  robots: { index: false, follow: false },
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en-IN" className={cn("font-sans", geist.variable)}>
      <body className="min-h-screen font-sans antialiased">{children}</body>
    </html>
  );
}
