"use client";

import { useTheme } from "next-themes";
import { useState } from "react";
import { lazily } from "@/components/app/lazily";
import { Moon, Sun } from "@/components/icons";
import { Button } from "@/components/ui/button";

const loadMenu = () => import("./ThemeMenu");
const ThemeMenu = lazily(() => loadMenu().then((m) => m.ThemeMenu), { loading: <ThemeButton />, missing: ThemeAgain });

export function ThemeButton(props: React.ComponentProps<typeof Button>) {
  return (
    <Button variant="ghost" size="icon" aria-label="Theme" {...props}>
      <Sun className="size-4 scale-100 rotate-0 transition-[scale,rotate] duration-300 ease-out-expo motion-reduce:transition-none dark:scale-0 dark:-rotate-90" />
      <Moon className="absolute size-4 scale-0 rotate-90 transition-[scale,rotate] duration-300 ease-out-expo motion-reduce:transition-none dark:scale-100 dark:rotate-0" />
    </Button>
  );
}

// Its code did not arrive: the same button, which asks for it again.
function ThemeAgain({ onRetry }: { onRetry: () => void }) {
  return <ThemeButton onClick={onRetry} />;
}

// Every page has this button and few visits open it, so the menu's code (about 30 KB) waits for a pointer or focus.
export function ThemeToggle() {
  const [used, setUsed] = useState(false);
  // A page that is always burgundy has nothing to choose.
  const { forcedTheme } = useTheme();
  if (forcedTheme) return null;
  if (used) return <ThemeMenu />;
  return (
    <ThemeButton aria-haspopup="menu" aria-expanded={false} onPointerEnter={() => void loadMenu()} onFocus={() => void loadMenu()} onClick={() => setUsed(true)} />
  );
}
