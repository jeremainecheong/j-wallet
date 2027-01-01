// Tailwind classes for the staff pages, on the same tokens as the rest of the
// app. Lines instead of boxes, 14 pixel text and rows 44 pixels high.
export const ui = {
  section: "space-y-4 border-t pt-7",
  sectionTitle: "text-[1.15rem] font-semibold tracking-tight",
  muted: "text-muted-foreground text-xs",
  mono: "font-mono text-xs",
  num: "tabular text-right",
  // A column a phone has no room for. What it says goes under the name there.
  wide: "max-md:hidden",
  tableWrap: "max-md:[&_td]:whitespace-nowrap focus-visible:ring-ring/50 overflow-x-auto outline-none focus-visible:ring-[3px]",
  table:
    "w-full caption-bottom text-sm [&_thead_tr]:border-b [&_th]:text-muted-foreground [&_th]:h-10 [&_th]:px-3 [&_th:first-child]:pl-0.5 [&_th:last-child]:pr-0.5 [&_th]:text-left [&_th]:align-middle [&_th]:text-sm [&_th]:font-medium [&_th]:whitespace-nowrap [&_th.tabular]:text-right [&_td]:px-3 [&_td:first-child]:pl-0.5 [&_td:last-child]:pr-0.5 [&_td]:py-3 [&_td]:align-top [&_tbody_tr]:border-b [&_tbody_tr]:border-border/60 [&_tbody_tr:last-child]:border-0 [&_tbody_tr]:transition-colors [&_tbody_tr:hover]:bg-accent/40 [&_a]:text-primary [&_a]:underline-offset-4 [&_a:hover]:underline",
  dl: "grid gap-x-6 gap-y-3 text-sm max-sm:gap-y-3.5 max-sm:[&_dd]:-mt-3 sm:grid-cols-[12rem_1fr] [&_dt]:text-muted-foreground [&_dd]:min-w-0 [&_dd]:break-all [&_a]:text-primary [&_a:hover]:underline",
  filters: "grid grid-cols-2 items-end gap-3 max-sm:[&_input]:w-full max-sm:[&_select]:w-full sm:flex sm:flex-wrap",
  field: "grid gap-1.5 text-sm font-medium [&>span]:text-muted-foreground [&>span]:text-xs",
  input:
    "border-input dark:bg-input/30 placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-10 min-w-0 rounded-[0.875rem] border bg-card px-3.5 py-1 text-sm font-normal outline-none focus-visible:ring-[3px]",
  // A native select (filters submit as a plain GET form) drawn like the shadcn Select trigger.
  select:
    "border-input dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 h-10 min-w-32 appearance-none rounded-[0.875rem] border bg-card select-chevron py-1 pr-9 pl-3.5 text-sm font-normal outline-none focus-visible:ring-[3px]",
  button:
    "bg-primary text-primary-foreground hover:bg-primary/90 inline-flex h-10 items-center justify-center rounded-full px-5 text-sm font-medium shadow-xs transition-colors",
  buttonGhost:
    "hover:bg-accent hover:text-accent-foreground inline-flex h-10 items-center justify-center rounded-full px-4 text-sm font-medium transition-colors",
  timeline:
    "relative space-y-5 border-l pl-6 text-sm [&>li]:relative [&>li]:before:bg-primary [&>li]:before:absolute [&>li]:before:top-1.5 [&>li]:before:-left-[1.8rem] [&>li]:before:size-2.5 [&>li]:before:rounded-full [&>li]:before:ring-4 [&>li]:before:ring-background [&>li]:before:content-['']",
} as const;
