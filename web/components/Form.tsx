"use client";

import { startTransition } from "react";

// A form that keeps what was typed when its action answers with an error.
// React empties a form after its action runs, whatever the answer was, so a
// single typo would cost everything entered. Sending it ourselves skips that.
// `action` stays for the moment before the page's scripts are ready.
export function Form({ action, ...props }: Omit<React.ComponentProps<"form">, "action" | "onSubmit"> & { action: (form: FormData) => void }) {
  return (
    <form
      action={action}
      onSubmit={(event) => {
        event.preventDefault();
        const form = new FormData(event.currentTarget, (event.nativeEvent as SubmitEvent).submitter);
        startTransition(() => action(form));
      }}
      {...props}
    />
  );
}
