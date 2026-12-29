"use client";

import * as React from "react";
import { cn } from "@/lib/utils";

// A one-time-code field drawn as separate digit boxes. It is a single real
// <input>, so paste, SMS/email autofill (autocomplete="one-time-code"), and
// screen readers all work as for any text field.
export function OtpInput({
  value,
  onChange,
  onComplete,
  length = 6,
  disabled,
  invalid,
  id,
  autoFocus,
  "aria-describedby": describedBy,
}: {
  value: string;
  onChange: (value: string) => void;
  onComplete?: (value: string) => void;
  length?: number;
  disabled?: boolean;
  invalid?: boolean;
  id?: string;
  autoFocus?: boolean;
  "aria-describedby"?: string;
}) {
  const [focused, setFocused] = React.useState(false);
  const digits = value.padEnd(length, " ").slice(0, length).split("");
  const active = Math.min(value.length, length - 1);

  return (
    <div className="relative">
      <input
        id={id}
        value={value}
        onChange={(event) => {
          const next = event.target.value.replace(/\D/g, "").slice(0, length);
          onChange(next);
          if (next.length === length && next !== value) onComplete?.(next);
        }}
        onFocus={() => setFocused(true)}
        onBlur={() => setFocused(false)}
        inputMode="numeric"
        autoComplete="one-time-code"
        pattern="\d*"
        maxLength={length}
        // Read-only rather than disabled: a disabled field drops focus, and after a wrong code the next one would go nowhere.
        readOnly={disabled}
        aria-disabled={disabled || undefined}
        autoFocus={autoFocus}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        spellCheck={false}
        className="absolute inset-0 z-10 h-full w-full cursor-text opacity-0 read-only:cursor-not-allowed"
      />
      <div className="flex justify-between gap-2" aria-hidden>
        {digits.map((digit, i) => (
          <div
            key={i}
            className={cn(
              "border-input dark:bg-input/30 tabular grid h-14 flex-1 place-items-center rounded-lg border text-2xl font-semibold shadow-xs transition-[color,box-shadow]",
              focused &&
                i === active &&
                !disabled &&
                "border-ring ring-ring/50 ring-[3px]",
              invalid && "border-destructive",
              disabled && "opacity-50",
            )}
          >
            {digit.trim() ||
              (focused && i === active && !disabled ? (
                <span className="bg-foreground h-6 w-px animate-pulse" />
              ) : null)}
          </div>
        ))}
      </div>
    </div>
  );
}
