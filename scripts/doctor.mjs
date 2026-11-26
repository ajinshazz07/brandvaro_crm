// Checks everything needed to run locally and says how to fix what is missing.
import { execFileSync } from "node:child_process";
import { existsSync } from "node:fs";
import net from "node:net";

const run = (cmd, args) => execFileSync(cmd, args, { stdio: "pipe" }).toString();
const works = (cmd, args) => { try { run(cmd, args); return true; } catch { return false; } };

// Try to connect rather than listen: catches servers bound to any local address.
const answers = (port, host) => new Promise((resolve) => {
  const socket = net.connect({ port, host });
  socket.once("connect", () => { socket.destroy(); resolve(true); });
  socket.once("error", () => resolve(false));
});
const portFree = async (port) => !(await answers(port, "127.0.0.1")) && !(await answers(port, "::1"));

let failed = false;
function report(ok, name, fix) {
  console.log(`${ok ? "  OK  " : " FAIL "} ${name}${ok ? "" : `\n        Fix: ${fix}`}`);
  if (!ok) failed = true;
}

const dbRunning = () => { try { return run("docker", ["compose", "ps", "--status", "running", "-q", "db"]).trim() !== ""; } catch { return false; } };

report(Number(process.versions.node.split(".")[0]) >= 24, `Node.js ${process.versions.node}`, "Install Node.js 24 or newer from https://nodejs.org");
report(works("docker", ["--version"]), "Docker installed", "Install Docker Desktop");
report(works("docker", ["info"]), "Docker running", "Open Docker Desktop and wait until it says it is running");
report(existsSync("apps/api/node_modules"), "API packages installed", "npm run setup");
report(existsSync("apps/admin/node_modules"), "Console packages installed", "npm run setup");
report(existsSync("apps/api/.env"), "apps/api/.env present", "npm run setup");
report(await portFree(3000), "Port 3000 free (console)", "Something is already running. Find it: lsof -i :3000, then stop it");
report(await portFree(4000), "Port 4000 free (API)", "Something is already running. Find it: lsof -i :4000, then stop it");
report(dbRunning() || (await portFree(5432)), "Port 5432 available (database)", "Another PostgreSQL is using it. Stop it, e.g. brew services stop postgresql");

console.log(failed ? "\nFix the FAIL lines above, then try again." : "\nEverything looks ready.");
process.exit(failed ? 1 : 0);
