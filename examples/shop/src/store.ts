// The shop's own records, in SQLite. J-Wallet knows about payments; which
// print to post and whether it was posted is the shop's business.
import { DatabaseSync } from "node:sqlite";

export type Status = "waiting" | "paid" | "refunding" | "refunded";

export interface Sale {
  id: string;
  product: string;
  amount: number;
  status: Status;
  jwallet_order: string | null;
}

export class Store {
  readonly #db: DatabaseSync;

  constructor(path: string) {
    this.#db = new DatabaseSync(path);
    this.#db.exec(`
      CREATE TABLE IF NOT EXISTS sales (
        id TEXT PRIMARY KEY,
        product TEXT NOT NULL,
        amount INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'waiting',
        jwallet_order TEXT UNIQUE,
        created TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      );
      -- Every webhook event handled so far. J-Wallet can deliver one twice.
      CREATE TABLE IF NOT EXISTS events (id TEXT PRIMARY KEY);
      CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL);
    `);
  }

  addSale(id: string, product: string, amount: number): void {
    this.#db.prepare("INSERT INTO sales (id, product, amount) VALUES (?, ?, ?)").run(id, product, amount);
  }

  linkOrder(id: string, order: string): void {
    this.#db.prepare("UPDATE sales SET jwallet_order = ? WHERE id = ?").run(order, id);
  }

  sale(id: string): Sale | undefined {
    return this.#db.prepare("SELECT * FROM sales WHERE id = ?").get(id) as Sale | undefined;
  }

  saleForOrder(order: string): Sale | undefined {
    return this.#db.prepare("SELECT * FROM sales WHERE jwallet_order = ?").get(order) as Sale | undefined;
  }

  sales(): Sale[] {
    return this.#db.prepare("SELECT * FROM sales ORDER BY created DESC, rowid DESC LIMIT 50").all() as unknown as Sale[];
  }

  setStatus(id: string, from: Status, to: Status): boolean {
    return this.#db.prepare("UPDATE sales SET status = ? WHERE id = ? AND status = ?").run(to, id, from).changes === 1;
  }

  /**
   * Runs work once per event, however often it is delivered. The event's id
   * and the work are saved together, so a crash halfway leaves neither.
   */
  once(eventId: string, work: () => void): boolean {
    this.#db.exec("BEGIN IMMEDIATE");
    try {
      const fresh = this.#db.prepare("INSERT OR IGNORE INTO events (id) VALUES (?)").run(eventId).changes === 1;
      if (fresh) work();
      this.#db.exec("COMMIT");
      return fresh;
    } catch (error) {
      this.#db.exec("ROLLBACK");
      throw error;
    }
  }

  setting(name: string): string | undefined {
    return (this.#db.prepare("SELECT value FROM settings WHERE name = ?").get(name) as { value: string } | undefined)?.value;
  }

  saveSetting(name: string, value: string): void {
    this.#db
      .prepare("INSERT INTO settings (name, value) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET value = excluded.value")
      .run(name, value);
  }

  close(): void {
    this.#db.close();
  }
}
