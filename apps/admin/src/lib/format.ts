/** Date and time as the client's staff read it, in the client's time zone. */
export function formatWhen(iso: string, timeZone: string) {
  return new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone }).format(new Date(iso));
}

export function formatPhone(phone: string) {
  return phone.startsWith("+91") && phone.length === 13 ? `+91 ${phone.slice(3, 8)} ${phone.slice(8)}` : phone;
}
