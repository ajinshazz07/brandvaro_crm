// Creates missing .env files from the examples and fills in settings added later.
// Never changes a value that is already set.
import { randomBytes } from "node:crypto";
import { appendFileSync, copyFileSync, existsSync, readFileSync } from "node:fs";

for (const [from, to] of [["apps/api/.env.example", "apps/api/.env"], ["apps/admin/.env.example", "apps/admin/.env.local"]]) {
  if (!existsSync(to)) {
    copyFileSync(from, to);
    console.log(`created ${to}`);
  }
}

// Local development values only. Staging and production set their own.
const api = "apps/api/.env";
for (const [name, value] of [["CORS_ORIGINS", "http://localhost:3000"], ["JWT_SECRET", randomBytes(32).toString("hex")]]) {
  const text = readFileSync(api, "utf8");
  if (!new RegExp(`^${name}=.+$`, "m").test(text)) {
    // A later line wins over an earlier empty one.
    appendFileSync(api, `${text.endsWith("\n") ? "" : "\n"}${name}=${value}\n`);
    console.log(`added ${name} to ${api}`);
  }
}
