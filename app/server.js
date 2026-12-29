// Demo app: a page that counts its visits, so there is data worth backing up.

import { createServer } from "node:http";
import pg from "pg";

const PORT = 3000;
const VERSION = process.env.APP_VERSION ?? "development";

// Connection details come from the standard PG* environment variables.
const database = new pg.Pool({ connectionTimeoutMillis: 3000 });
database.on("error", (error) => console.error("Database connection lost:", error.message));

await database.query(`
  CREATE TABLE IF NOT EXISTS visits (
    day date PRIMARY KEY,
    total integer NOT NULL
  )
`);

async function recordVisit() {
  await database.query(`
    INSERT INTO visits (day, total) VALUES (CURRENT_DATE, 1)
    ON CONFLICT (day) DO UPDATE SET total = visits.total + 1
  `);
}

async function countVisits() {
  const { rows } = await database.query("SELECT COALESCE(SUM(total), 0)::int AS total FROM visits");
  return rows[0].total;
}

const page = (visits) => `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>Server blueprint</title>
<h1>It works</h1>
<p>Visits: ${visits}</p>
<p>Version: ${VERSION}</p>
</html>
`;

async function handle(request, response) {
  const { pathname } = new URL(request.url, "http://localhost");

  if (pathname === "/health") {
    const status = { version: VERSION, visits: await countVisits() };
    response.writeHead(200, { "Content-Type": "application/json" }).end(JSON.stringify(status));
  } else if (pathname === "/") {
    await recordVisit();
    const html = page(await countVisits());
    response.writeHead(200, { "Content-Type": "text/html; charset=utf-8" }).end(html);
  } else {
    response.writeHead(404, { "Content-Type": "text/plain" }).end("Not found\n");
  }
}

const server = createServer((request, response) => {
  handle(request, response).catch((error) => {
    console.error("Request failed:", error.message);
    response.writeHead(503, { "Content-Type": "text/plain" }).end("Temporarily unavailable\n");
  });
});

server.listen(PORT, () => console.log(`Version ${VERSION} is listening on port ${PORT}`));

process.on("SIGTERM", () => {
  server.close(() => database.end());
});
