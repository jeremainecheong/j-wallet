import * as React from "react";
import { Slot } from "radix-ui";
import { cva, type VariantProps } from "class-variance-authority";

import { cn } from "@/lib/utils";

// Not on paper: nobody can press it there.
const buttonVariants = cva(
  "inline-flex items-center print:hidden justify-center gap-2 whitespace-nowrap rounded-full text-sm font-medium transition-[color,background-color,border-color,box-shadow,opacity,scale] duration-150 ease-out-expo active:scale-[0.97] motion-reduce:transition-[color,background-color,opacity] motion-reduce:active:scale-none disabled:pointer-events-none disabled:opacity-50 [&_svg]:pointer-events-none [&_svg:not([class*='size-'])]:size-4 shrink-0 [&_svg]:shrink-0 outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] aria-invalid:ring-destructive/20 dark:aria-invalid:ring-destructive/40 aria-invalid:border-destructive big-text:max-w-full big-text:shrink big-text:text-center big-text:whitespace-normal",
  {
    variants: {
      variant: {
        default:
          "sheen bg-primary text-primary-foreground shadow-[inset_0_1px_0_oklch(1_0_0/0.18),0_1px_2px_oklch(0.2_0_0/0.25)] hover:bg-primary/92",
        gold: "bg-gold text-gold-foreground shadow-[inset_0_1px_0_oklch(1_0_0/0.45),0_8px_24px_-12px_oklch(0_0_0/0.35)] hover:brightness-105",
        vault: "border border-white/20 bg-white/5 text-vault-foreground hover:bg-white/12",
        destructive:
          "bg-destructive text-[#fff] shadow-xs hover:bg-destructive/90 focus-visible:ring-destructive/20 dark:focus-visible:ring-destructive/40 dark:bg-destructive/60",
        outline:
          "border border-input bg-background shadow-xs hover:bg-accent hover:text-accent-foreground dark:bg-input/30 dark:border-input dark:hover:bg-input/50",
        secondary: "bg-secondary text-secondary-foreground shadow-xs hover:bg-secondary/80",
        ghost: "hover:bg-accent hover:text-accent-foreground dark:hover:bg-accent/50",
        link: "text-primary underline-offset-4 hover:underline",
      },
      size: {
        // At double size its words may take two lines.
        default: "h-9 px-4 py-2 has-[>svg]:px-3 big-text:h-auto big-text:min-h-9 big-text:py-1",
        sm: "h-8 gap-1.5 px-3.5 has-[>svg]:px-3 big-text:h-auto big-text:min-h-8 big-text:py-1",
        lg: "h-11 px-6 text-[0.95rem] has-[>svg]:px-5 big-text:h-auto big-text:min-h-11 big-text:py-1.5",
        xl: "h-14 px-8 text-[1.05rem] font-semibold has-[>svg]:px-7 big-text:h-auto big-text:min-h-12 big-text:px-5 big-text:py-2",
        icon: "size-9",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  },
);

function Button({
  className,
  variant,
  size,
  asChild = false,
  ...props
}: React.ComponentProps<"button"> &
  VariantProps<typeof buttonVariants> & {
    asChild?: boolean;
  }) {
  const Comp = asChild ? Slot.Root : "button";

  return <Comp data-slot="button" className={cn(buttonVariants({ variant, size, className }))} {...props} />;
}

export { Button, buttonVariants };
