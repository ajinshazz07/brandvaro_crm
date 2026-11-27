// Shared building blocks for console screens, on top of the shadcn/ui components.
import { AlertCircle, Inbox, TriangleAlert } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { Table as UiTable, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { type ApiLead, type LeadStatus, STATUS_LABEL } from "@/lib/api-types";
import { formatPhone, formatWhen } from "@/lib/format";
import { cn } from "@/lib/utils";

export function PageTitle({ title, text, actions }: { title: string; text: string; actions?: ReactNode }) {
  return (
    <header className="mb-6 flex flex-wrap items-end justify-between gap-4">
      <div>
        <h1 className="text-2xl font-semibold tracking-tight">{title}</h1>
        <p className="mt-1 text-sm text-muted-foreground">{text}</p>
      </div>
      {actions}
    </header>
  );
}

/** Marks a screen that still shows made-up data. */
export const SampleNotice = () => (
  <Alert className="mb-6 border-transparent bg-warning text-warning-foreground">
    <TriangleAlert />
    <AlertDescription className="text-warning-foreground">Sample data only. Nothing on this screen is saved or comes from the database yet.</AlertDescription>
  </Alert>
);

export const Empty = ({ text }: { text: string }) => (
  <div className="flex flex-col items-center gap-2 rounded-xl border border-dashed bg-card px-6 py-10 text-center text-sm text-muted-foreground">
    <Inbox aria-hidden className="size-6" />
    {text}
  </div>
);

export const ErrorNotice = ({ error }: { error: { message: string } }) => (
  <Alert variant="destructive" role="alert">
    <AlertCircle />
    <AlertTitle>Couldn&apos;t load this</AlertTitle>
    <AlertDescription>{error.message}</AlertDescription>
  </Alert>
);

export const Loading = () => (
  <div aria-busy="true" aria-label="Loading" className="space-y-3">
    <Skeleton className="h-10 w-full" />
    <Skeleton className="h-40 w-full" />
  </div>
);

export const ActiveBadge = ({ active }: { active: boolean }) => (
  <Badge className={active ? "bg-status-sold text-status-sold-foreground" : "bg-status-lost text-status-lost-foreground"}>
    {active ? "Active" : "Inactive"}
  </Badge>
);

const statusStyle: Record<LeadStatus, string> = {
  NEW: "bg-status-new text-status-new-foreground",
  ASSIGNED: "bg-status-assigned text-status-assigned-foreground",
  FOLLOW_UP: "bg-status-follow-up text-status-follow-up-foreground",
  SOLD: "bg-status-sold text-status-sold-foreground",
  LOST: "bg-status-lost text-status-lost-foreground",
};

export function StatusBadge({ status }: { status: LeadStatus }) {
  return <Badge className={statusStyle[status]}>{STATUS_LABEL[status]}</Badge>;
}

/** A bordered table. Rows may be plain <tr>/<td>. */
export function Table({ head, children }: { head: string[]; children: ReactNode }) {
  return (
    <div className="overflow-hidden rounded-xl border bg-card">
      <UiTable className="min-w-[560px] [&_td]:px-4 [&_td]:py-3 [&_tbody_tr]:border-b [&_tbody_tr:last-child]:border-0 [&_tbody_tr]:hover:bg-muted/50">
        <TableHeader className="bg-muted/50">
          <TableRow>{head.map((h, i) => <TableHead key={`${h}-${i}`} className="px-4 text-xs font-medium tracking-wide text-muted-foreground uppercase">{h}</TableHead>)}</TableRow>
        </TableHeader>
        <TableBody>{children}</TableBody>
      </UiTable>
    </div>
  );
}

export function LeadTable({ leads, showClient = false, empty = "No leads here." }: { leads: ApiLead[]; showClient?: boolean; empty?: string }) {
  if (leads.length === 0) return <Empty text={empty} />;
  return (
    <Table head={["Lead", "Phone", "Branch", "Assigned to", "Status", "Follow-up"]}>
      {leads.map((l) => (
        <TableRow key={l.id}>
          <TableCell>
            <Link href={`/leads/${l.id}`} className="font-medium hover:underline">{l.name}</Link>
            <div className="text-xs text-muted-foreground">{l.source === "META" ? "Meta" : "Manual"}{showClient ? ` · ${l.tenant.name}` : ""}</div>
          </TableCell>
          <TableCell className="tabular-nums">{formatPhone(l.phone)}</TableCell>
          <TableCell className={cn(!l.branch && "text-warning-foreground")}>{l.branch?.name ?? "Needs routing"}</TableCell>
          <TableCell>{l.assignee?.name ?? <span className="text-muted-foreground">Unassigned</span>}</TableCell>
          <TableCell><StatusBadge status={l.status} /></TableCell>
          <TableCell>{l.followUps[0] ? formatWhen(l.followUps[0].dueAt, l.tenant.timeZone) : "—"}</TableCell>
        </TableRow>
      ))}
    </Table>
  );
}
