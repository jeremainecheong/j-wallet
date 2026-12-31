// What was measured away from the demo server, for the page at /engineering. Add a row when a test has a new result:
// a number somebody can check, what it was measured on, and the command that repeats it. Never an estimate or a target. A row no
// story there names (components/engineering/stories.ts) stands in the list at its end.

export type Measured = { id: string; figure: string; what: string; how: string; command: string; on: Machine; when: string };

/** Where. A figure only means something next to the machine it was made on. */
export type Machine = keyof typeof MACHINES;
export const MACHINES = {
  cloud: "One cloud machine, 4 processors and 16 GB, running the load, every service and the database",
  cluster: "A small Kubernetes cluster on that same machine: three database servers, two copies of each service",
} as const;

export const MEASURED: Measured[] = [
  {
    id: "together",
    figure: "754 a second",
    what: "payments on one machine where the first version managed 108",
    how: "Payments that arrive together now share one trip to the books. Each one also leaves nine entries fewer behind. Old and new took turns on copies of the same data, and every balance was counted again after each run. That was with small books: with 102 million ledger lines the same machine takes 447. We were after ten times as many and got seven: now the machine itself has no more to give.",
    command: "jwallet-loadgen run --scenarios ready-orders",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    id: "ledger",
    figure: "50,526 a second",
    what: "payments written down by a ledger we built ourselves, where the database managed 3,770",
    how: "It keeps balances in memory and does nothing but keep the books, so this is not how fast a whole payment is. Each one is on disk before anybody hears yes. 300 people at once, middle of three rounds, every balance added up again. It runs beside the real books to be compared with them, and nothing depends on it. The idea is TigerBeetle’s.",
    command: "make engine-bench",
    on: "cloud",
    when: "31 December 2026",
  },
  {
    id: "fuzz",
    figure: "4,494",
    what: "payments, transfers and refunds with lost answers and doubled requests, and the books agree to the cent",
    how: "Random movements, many of them sent twice or answered late, compared with a second set of books kept apart. We also broke the service on purpose, twice, to see whether the test notices. It does.",
    command: "make fuzz",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    id: "thief",
    figure: "95 of 95",
    what: "hidden patterns found while we killed the program that looks for them, and nobody else accused",
    how: "Two runs with thieves among ordinary payments, while Flink’s worker, its manager and Kafka were each killed. A crash makes it late, and it forgets nothing. On a quiet day core knows about a second after the last transfer of a chain: 0.96 s in the middle of 40 tries, 1.8 s for the slowest two. The thieves are our own invention, so this says that the patterns work, not how much real fraud there would be.",
    command: "make fraud-drill",
    on: "cloud",
    when: "1 January 2027",
  },
  {
    id: "torture",
    figure: "0 of 5,525",
    what: "confirmed payments lost, doubled or out of order while we broke 65 things in 10 minutes",
    how: "Servers killed, frozen and cut off from each other, clocks set wrong. A judge then compared what every customer was told with the books: 18,883 balances and 31,812 refusals as well. Four mistakes put in on purpose were all caught.",
    command: "make torture",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    id: "prove",
    figure: "2,419,427",
    what: "situations two payouts can get into, and the money is right in every one",
    how: "A program tried every order in which answers can be lost and steps can fail, in a small model of the design. It covers the design, not the code. Writing it turned up a real fault, since fixed.",
    command: "make prove",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    id: "move",
    figure: "0 of 3,938",
    what: "requests failed while a busy shop moved to another database and back, four times",
    how: "Each switch held its payments for a third to half a second, and nobody saw an error. Then we killed the program that does it at every step, both ways: 3,704 more payments, none lost or doubled, and every balance the same on both sides.",
    command: "make move-drill move-kills",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    id: "years",
    figure: "202 million",
    what: "ledger lines in the books, and paying still takes 112 ms",
    how: "Two years of invented business: 44 million payments by 2.2 million customers at 20,000 shops, with seasons, regulars, refunds and disputes. Every balance was then added up again from its lines, and all of them match to the cent. Paying was timed with eight people at once; half were faster.",
    command: "jwallet-loadgen history",
    on: "cloud",
    when: "30 December 2026",
  },
  {
    id: "killed",
    figure: "0 of 686",
    what: "confirmed payments lost when the service that moves money was killed",
    how: "Killed without warning at 30 requests a second. No first try failed either: callers waited a moment and asked again.",
    command: "make kill-drill",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    id: "release",
    figure: "0 of 4,133",
    what: "payments lost while a new version went live, and then the old one came back",
    how: "Database changes included. One request in 13,931 needed a second try.",
    command: "test/recovery/release_drill.sh",
    on: "cluster",
    when: "29 December 2026",
  },
  {
    id: "busy",
    figure: "100%",
    what: "of payments answered within a second at 200 requests a second, a third more than it can carry",
    how: "Browsing is told to come back a moment later, so that paying never is. Before that rule it was 52%.",
    command: "make ramp",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    id: "restore",
    figure: "11 seconds",
    what: "from a lost database to a restored one",
    how: "36,000 journals from a backup, then every journal, line and balance compared with what the lost server held.",
    command: "make restore-drill",
    on: "cloud",
    when: "29 December 2026",
  },
  {
    id: "tamper",
    figure: "10 of 10",
    what: "ways to change the past caught, with every right on the database",
    how: "Amounts, dates, deleted and invented payments, forged seals. Ordinary bookkeeping noticed one of them, the nightly check nine. The last, with a stolen signing key, only the customer’s own device could catch, and did.",
    command: "make tamper-drill",
    on: "cloud",
    when: "30 December 2026",
  },
];
