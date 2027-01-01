// Tailwind classes for the ops pages, on the same tokens as the shadcn
// components, so plain tables and definition lists match the rest of the app.
export const ui = {
  pageTitle: "font-display text-3xl leading-[1.1] md:text-[2.25rem]",
  // Pulled up against the page title (pages stack them in a space-y-6 parent).
  lead: "text-muted-foreground -mt-5 max-w-3xl text-[0.95rem] text-pretty",
  // A table inside a section runs flush to the section's edges: one frame, not two.
  section:
    "bg-card text-card-foreground border-border/70 space-y-4 rounded-3xl border p-6 shadow-[0_10px_30px_-18px_oklch(0.25_0_0/0.18)] dark:shadow-none [&_.ops-table]:-mx-6 [&_.ops-table]:rounded-none [&_.ops-table]:border-x-0 [&_.ops-table]:border-b-0 [&_.ops-table]:bg-transparent [&_.ops-table]:shadow-none",
  sectionTitle: "text-lg font-semibold tracking-tight",
  muted: "text-muted-foreground text-xs",
  mono: "font-mono text-xs",
  num: "tabular text-right",
  tableWrap: "ops-table max-md:[&_td]:whitespace-nowrap bg-card border-border/70 focus-visible:ring-ring/50 overflow-x-auto rounded-3xl border outline-none focus-visible:ring-[3px]",
  table:
    "w-full caption-bottom text-sm [&_thead_tr]:border-b [&_th]:text-muted-foreground [&_th]:h-10 [&_th]:px-4 [&_th]:text-left [&_th]:align-middle [&_th]:text-[0.7rem] [&_th]:font-semibold [&_th]:tracking-[0.08em] [&_th]:uppercase [&_th]:whitespace-nowrap [&_th.tabular]:text-right [&_td]:px-4 [&_td]:py-3 [&_td]:align-top [&_tbody_tr]:border-b [&_tbody_tr]:border-border/60 [&_tbody_tr:last-child]:border-0 [&_tbody_tr]:transition-colors [&_tbody_tr:hover]:bg-accent/40 [&_a]:text-primary [&_a]:underline-offset-4 [&_a:hover]:underline",
  dl: "grid gap-x-6 gap-y-3 text-sm sm:grid-cols-[12rem_1fr] [&_dt]:text-muted-foreground [&_dd]:min-w-0 [&_dd]:break-all [&_a]:text-primary [&_a:hover]:underline",
  tabs: "bg-muted text-muted-foreground inline-flex h-10 big-text:h-auto big-text:flex-wrap big-text:rounded-3xl w-fit items-center rounded-full p-1",
  tab: "hover:text-foreground inline-flex h-full big-text:h-11 items-center rounded-full px-4 max-[22rem]:px-3 text-sm font-medium transition-colors",
  tabActive: "bg-vault text-gold inline-flex h-full big-text:h-11 items-center rounded-full px-4 max-[22rem]:px-3 text-sm font-medium shadow-sm",
  tiles:
    "grid gap-4 sm:grid-cols-2 lg:grid-cols-4 [&>*:first-child]:bg-vault [&>*:first-child]:ring-foil [&>*:first-child]:border-0 [&>*:first-child_*]:text-vault-foreground [&>*:first-child>div:first-child]:text-gold",
  tile: "bg-card border-border/70 space-y-2 rounded-3xl border p-6",
  tileLabel: "text-muted-foreground text-sm",
  tileValue: "tabular text-[2rem] leading-tight font-semibold tracking-tight",
  filters: "flex flex-wrap items-end gap-3",
  field: "grid gap-1.5 text-sm font-medium [&>span]:text-muted-foreground [&>span]:text-xs",
  input:
    "border-input dark:bg-input/30 placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-10 min-w-0 rounded-xl border bg-card px-3 py-1 text-sm font-normal shadow-xs outline-none focus-visible:ring-[3px]",
  // A native select (filters submit as a plain GET form) drawn like the shadcn Select trigger.
  select:
    "border-input dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 h-10 min-w-32 appearance-none rounded-xl border bg-card select-chevron py-1 pr-9 pl-3 text-sm font-normal shadow-xs outline-none focus-visible:ring-[3px]",
  inputWide:
    "border-input dark:bg-input/30 placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-10 w-full flex-1 sm:min-w-96 rounded-xl border bg-card px-3 py-1 font-mono text-sm font-normal shadow-xs outline-none focus-visible:ring-[3px]",
  button:
    "bg-primary text-primary-foreground hover:bg-primary/90 inline-flex h-10 items-center justify-center rounded-full px-5 text-sm font-medium shadow-xs transition-colors",
  buttonGhost:
    "hover:bg-accent hover:text-accent-foreground inline-flex h-10 items-center justify-center rounded-full px-4 text-sm font-medium transition-colors",
  journal: "bg-card border-border/70 space-y-3 rounded-3xl border p-6",
  journalHead: "flex flex-wrap items-baseline gap-x-3 gap-y-1 text-sm",
  timeline:
    "relative space-y-5 border-l pl-6 text-sm [&>li]:relative [&>li]:before:bg-gold [&>li]:before:absolute [&>li]:before:top-1.5 [&>li]:before:-left-[1.8rem] [&>li]:before:size-2.5 [&>li]:before:rounded-full [&>li]:before:ring-4 [&>li]:before:ring-background [&>li]:before:content-['']",
} as const;
