// Creates missing .env files from the examples. Never overwrites existing ones.
import { copyFileSync, existsSync } from "node:fs";

for (const [from, to] of [["apps/api/.env.example", "apps/api/.env"], ["apps/admin/.env.example", "apps/admin/.env.local"]]) {
  if (!existsSync(to)) {
    copyFileSync(from, to);
    console.log(`created ${to}`);
  }
}
