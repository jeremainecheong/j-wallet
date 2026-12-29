import { ApiError } from "@/lib/edge";
import { hoursCsv } from "@/lib/merchant/hours";
import { hoursQuery, readPeople } from "@/lib/merchant/readHours";

const sorry = (message: string, status: number) => new Response(message, { status, headers: { "content-type": "text/plain; charset=utf-8" } });

// Hours, sales and tips of each person, for whoever does the payroll. day: the first day on the reader's clock, for the file's name.
export async function GET(request: Request): Promise<Response> {
  const query = hoursQuery(request.url);
  const day = new URL(request.url).searchParams.get("day") ?? "";
  if (!query || !/^\d{4}-\d\d-\d\d$/.test(day)) return sorry("These days are not valid.", 400);
  try {
    return new Response(hoursCsv(await readPeople(query)), {
      headers: {
        "content-type": "text/csv; charset=utf-8",
        "content-disposition": `attachment; filename="hours-${day}.csv"`,
        "cache-control": "private, no-store",
      },
    });
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    return sorry(error.message, error.status);
  }
}
