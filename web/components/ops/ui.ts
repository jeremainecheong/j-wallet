// Tailwind classes for the ops pages, on the same tokens as the shadcn
// components, so plain tables and definition lists match the rest of the app.
export const ui = {
  pageTitle: "text-2xl font-semibold tracking-tight",
  lead: "text-muted-foreground max-w-3xl text-sm",
  section: "bg-card text-card-foreground space-y-4 rounded-xl border p-6 shadow-sm",
  sectionTitle: "text-base font-semibold",
  muted: "text-muted-foreground text-xs",
  mono: "font-mono text-xs",
  num: "tabular text-right",
  tableWrap: "bg-card overflow-x-auto rounded-xl border shadow-sm",
  table:
    "w-full caption-bottom text-sm [&_thead_tr]:border-b [&_th]:text-muted-foreground [&_th]:h-10 [&_th]:px-4 [&_th]:text-left [&_th]:align-middle [&_th]:font-medium [&_th]:whitespace-nowrap [&_th.tabular]:text-right [&_td]:px-4 [&_td]:py-3 [&_td]:align-top [&_tbody_tr]:border-b [&_tbody_tr:last-child]:border-0 [&_tbody_tr]:transition-colors [&_tbody_tr:hover]:bg-muted/50 [&_a]:text-primary [&_a]:underline-offset-4 [&_a:hover]:underline",
  dl: "grid gap-x-6 gap-y-3 text-sm sm:grid-cols-[12rem_1fr] [&_dt]:text-muted-foreground [&_dd]:min-w-0 [&_dd]:break-all [&_a]:text-primary [&_a:hover]:underline",
  tabs: "bg-muted text-muted-foreground inline-flex h-9 w-fit items-center rounded-lg p-[3px]",
  tab: "hover:text-foreground inline-flex h-full items-center rounded-md px-3 text-sm font-medium transition-colors",
  tabActive: "bg-background text-foreground inline-flex h-full items-center rounded-md px-3 text-sm font-medium shadow-sm",
  tiles: "grid gap-4 sm:grid-cols-3",
  tile: "bg-card space-y-1 rounded-xl border p-5 shadow-sm",
  tileLabel: "text-muted-foreground text-sm",
  tileValue: "tabular text-2xl font-semibold",
  filters: "flex flex-wrap items-end gap-3",
  field: "grid gap-1.5 text-sm font-medium [&>span]:text-muted-foreground [&>span]:text-xs",
  input:
    "border-input dark:bg-input/30 placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-9 min-w-0 rounded-md border bg-transparent px-3 py-1 text-sm font-normal shadow-xs outline-none focus-visible:ring-[3px]",
  inputWide:
    "border-input dark:bg-input/30 placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-9 w-full min-w-72 flex-1 rounded-md border bg-transparent px-3 py-1 font-mono text-sm font-normal shadow-xs outline-none focus-visible:ring-[3px]",
  button:
    "bg-primary text-primary-foreground hover:bg-primary/90 inline-flex h-9 items-center justify-center rounded-md px-4 text-sm font-medium shadow-xs transition-colors",
  journal: "bg-card space-y-3 rounded-xl border p-5 shadow-sm",
  journalHead: "flex flex-wrap items-baseline gap-x-3 gap-y-1 text-sm",
  timeline:
    "relative space-y-5 border-l pl-6 text-sm [&>li]:relative [&>li]:before:bg-primary [&>li]:before:absolute [&>li]:before:top-1.5 [&>li]:before:-left-[1.8rem] [&>li]:before:size-2.5 [&>li]:before:rounded-full [&>li]:before:ring-4 [&>li]:before:ring-background [&>li]:before:content-['']",
} as const;
