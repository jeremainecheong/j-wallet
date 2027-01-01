"use client";

import { useTheme } from "next-themes";
import { Toaster as Sonner, type ToasterProps } from "sonner";
import { AlertCircle, CheckCircle2, Loader2, X } from "@/components/icons";

// What the notes look like is in app/notes.css.
const Toaster = ({ ...props }: ToasterProps) => {
  const { theme = "system" } = useTheme();

  return (
    <Sonner
      theme={theme as ToasterProps["theme"]}
      className="toaster group"
      icons={{
        success: <CheckCircle2 className="size-5" aria-hidden />,
        error: <AlertCircle className="size-5" aria-hidden />,
        info: <AlertCircle className="size-5" aria-hidden />,
        loading: <Loader2 className="size-5 animate-spin" aria-hidden />,
        close: <X className="size-4" aria-hidden />,
      }}
      style={
        {
          "--width": "25rem",
          "--border-radius": "1.125rem",
          "--normal-bg": "var(--popover)",
          "--normal-text": "var(--popover-foreground)",
          "--normal-border": "var(--border)",
        } as React.CSSProperties
      }
      {...props}
    />
  );
};

export { Toaster };
