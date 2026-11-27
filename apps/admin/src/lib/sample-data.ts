// SAMPLE DATA for the integrations screen, until Meta and Pabbly are connected.
import type { Integration } from "./types";

export const integrations: Integration[] = [
  { name: "Meta lead ads", purpose: "Brings in new leads", connected: false },
  { name: "Pabbly", purpose: "Forwards and maps lead fields", connected: false },
  { name: "Firebase Cloud Messaging", purpose: "Push notifications to phones", connected: false },
];
