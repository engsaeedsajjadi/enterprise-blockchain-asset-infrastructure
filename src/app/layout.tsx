import type { Metadata } from "next";
import type { ReactNode } from "react";
import "./globals.css";

export const metadata: Metadata = {
  title: "Atlas — Digital Asset Infrastructure",
  description:
    "A non-custodial control room for on-chain digital assets, token supply and treasury operations.",
  applicationName: "Atlas",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
