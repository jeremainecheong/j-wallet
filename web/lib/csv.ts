// A spreadsheet runs a cell that starts with one of these. For anything a person typed: a quote mark makes it text.
export const csvText = (value: string) => (/^[=+\-@\t\r]/.test(value) ? `'${value}` : value);
const cell = (value: string) => (/[",\r\n]/.test(value) ? `"${value.replace(/"/g, '""')}"` : value);

// The mark at the front tells Excel the letters are UTF-8.
export const csv = (rows: string[][]): string => `\uFEFF${rows.map((row) => row.map(cell).join(",")).join("\r\n")}\r\n`;
