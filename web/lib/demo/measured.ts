// What was measured away from the demo server, for the page at /demo/engine. Add a row when a test has a new result:
// a number somebody can check, what it was measured on, and the command that repeats it. Never an estimate or a target.

export type Measured = { figure: string; what: string; how: string; command: string; on: Machine; when: string };

/** Where. A figure only means something next to the machine it was made on. */
export type Machine = keyof typeof MACHINES;
export const MACHINES = {
  cloud: "One cloud machine, 4 processors and 16 GB, running the load, every service and the database",
  cluster: "A small Kubernetes cluster on that same machine: three database servers, two copies of each service",
} as const;

export const MEASURED: Measured[] = [
  {
    figure: "0 of 5,525",
    what: "confirmed payments lost, doubled or out of order while we broke 65 things in 10 minutes",
    how: "Servers killed, frozen and cut off from each other, clocks set wrong. A judge then compared what every customer was told with the books: 18,883 balances and 31,812 refusals as well. Four mistakes put in on purpose were all caught.",
    command: "make torture",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    figure: "2,419,427",
    what: "situations two payouts can get into, and the money is right in every one",
    how: "A program tried every order in which answers can be lost and steps can fail, in a small model of the design. It covers the design, not the code. Writing it turned up a real fault, since fixed.",
    command: "make prove",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    figure: "0 of 5,185",
    what: "requests failed while a busy shop moved to another database and back, four times",
    how: "Each switch held its payments for a third to half a second; nobody saw an error, and one that took too long undid itself. Then we killed the program that does it at every step, both ways: 2,309 more payments, none lost or doubled, and every balance the same on both sides.",
    command: "make move-drill move-kills",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    figure: "20 million",
    what: "payments in the books, and paying still takes 133 ms",
    how: "Two years of invented business: 2 million customers, 20,000 shops and 87 million ledger lines. Then 99,245 payments and 423,674 transfers on top, every one right to the cent.",
    command: "jwallet-loadgen history",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    figure: "0 of 686",
    what: "confirmed payments lost when the service that moves money was killed",
    how: "Killed without warning at 30 requests a second. No first try failed either: callers waited a moment and asked again.",
    command: "make kill-drill",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    figure: "0 of 4,133",
    what: "payments lost while a new version went live, and then the old one came back",
    how: "Database changes included. One request in 13,931 needed a second try.",
    command: "test/recovery/release_drill.sh",
    on: "cluster",
    when: "29 December 2026",
  },
  {
    figure: "100%",
    what: "of payments answered within a second at 200 requests a second, a third more than it can carry",
    how: "Browsing is told to come back a moment later, so that paying never is. Before that rule it was 52%.",
    command: "make ramp",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    figure: "11 seconds",
    what: "from a lost database to a restored one",
    how: "36,000 journals from a backup, then every journal, line and balance compared with what the lost server held.",
    command: "make restore-drill",
    on: "cloud",
    when: "29 December 2026",
  },
];
