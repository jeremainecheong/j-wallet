"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import styles from "@/app/(ops)/ops.module.css";

const links = [
  { href: "/recon", label: "Reconciliation" },
  { href: "/disputes", label: "Disputes" },
  { href: "/ledger", label: "Ledger lookup" },
];

// Rendered in the layout's Suspense fallback (no active link) and, once the
// path is known, by OpsNav.
export function OpsNavLinks({ pathname }: { pathname: string | null }) {
  return (
    <nav className={styles.nav} aria-label="Ops">
      {links.map((link) => {
        const active = !!pathname && (pathname === link.href || pathname.startsWith(`${link.href}/`));
        return (
          <Link key={link.href} href={link.href} className={active ? styles.navLinkActive : styles.navLink}
            aria-current={active ? "page" : undefined}>
            {link.label}
          </Link>
        );
      })}
    </nav>
  );
}

export function OpsNav() {
  return <OpsNavLinks pathname={usePathname()} />;
}
