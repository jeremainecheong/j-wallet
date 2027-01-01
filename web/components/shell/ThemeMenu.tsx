"use client";

import { useState } from "react";
import { Check, Monitor, Moon, Sun } from "@/components/icons";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { chooseTheme, useTheme } from "@/lib/theme";
import { ThemeButton } from "./ThemeToggle";

const CHOICES = [
  { value: "light", label: "Light", Icon: Sun },
  { value: "dark", label: "Dark", Icon: Moon },
  { value: "system", label: "System", Icon: Monitor },
] as const;

// The menu behind the theme button. It mounts on the first click, already open.
export function ThemeMenu() {
  const theme = useTheme();
  const [open, setOpen] = useState(true);
  return (
    <DropdownMenu open={open} onOpenChange={setOpen}>
      <DropdownMenuTrigger asChild>
        <ThemeButton />
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end">
        {CHOICES.map(({ value, label, Icon }) => (
          <DropdownMenuItem key={value} aria-current={value === theme || undefined} onSelect={() => chooseTheme(value)}>
            <Icon /> {label}
            {value === theme && <Check className="ml-auto" />}
          </DropdownMenuItem>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
