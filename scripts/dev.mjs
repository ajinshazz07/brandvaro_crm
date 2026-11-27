// Starts the database, API and console together. Ctrl+C stops the API and console.
import { spawn, spawnSync } from "node:child_process";

const step = (cmd, args, help) => {
  if (spawnSync(cmd, args, { stdio: "inherit" }).status !== 0) {
    console.error(`\n${help}`);
    process.exit(1);
  }
};

step(process.execPath, ["scripts/env.mjs"], "The .env files could not be prepared.");
step(process.execPath, ["scripts/doctor.mjs"], "Not starting until the problems above are fixed.");
console.log("\nStarting the database...");
step("docker", ["compose", "up", "-d", "--wait"], "The database did not start. See: docker compose logs db");

console.log("\nUpdating the database schema...");
for (const script of ["db:generate", "db:deploy"]) {
  step("npm", ["run", script, "--prefix", "apps/api"], "The database schema was not updated. Read the error above.");
}

const children = [];
let stopping = false;
function stop(code = 0) {
  if (stopping) return;
  stopping = true;
  // Each app is its own process group, so this also stops the watchers it started.
  for (const child of children) { try { process.kill(-child.pid, "SIGTERM"); } catch {} }
  setTimeout(() => process.exit(code), 1000);
}

function start(label, dir, script) {
  const child = spawn("npm", ["run", script], { cwd: dir, detached: true, stdio: ["ignore", "pipe", "pipe"] });
  const print = (data) => {
    for (const line of data.toString().split("\n")) if (line.trim()) console.log(`[${label}] ${line}`);
  };
  child.stdout.on("data", print);
  child.stderr.on("data", print);
  child.on("exit", (code) => {
    if (!stopping) console.error(`[${label}] stopped unexpectedly (code ${code}). Stopping everything.`);
    stop(code ?? 1);
  });
  children.push(child);
}

start("api", "apps/api", "start:dev");
start("web", "apps/admin", "dev");
console.log("\nConsole: http://localhost:3000    API: http://localhost:4000/api/health/ready    Ctrl+C to stop\n");

process.on("SIGINT", () => stop(0));
process.on("SIGTERM", () => stop(0));
