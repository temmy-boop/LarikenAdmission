import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Button, Card, Spinner } from '@/components/ui';

interface LogRow {
  id: string;
  channel: string;
  recipient: string;
  template: string;
  status: string;
  error: string | null;
  created_at: string;
}

const tone: Record<string, 'green' | 'amber' | 'slate'> = {
  SENT: 'green',
  FAILED: 'amber',
  SKIPPED: 'slate',
  QUEUED: 'slate',
};

export default function Notifications() {
  const [page, setPage] = useState(1);
  const perPage = 20;

  const logs = useQuery({
    queryKey: ['admin', 'message-log'],
    queryFn: async (): Promise<LogRow[]> => {
      const { data, error } = await supabase
        .from('message_log')
        .select('id, channel, recipient, template, status, error, created_at')
        .order('created_at', { ascending: false })
        .limit(200);
      if (error) throw error;
      return (data ?? []) as LogRow[];
    },
  });

  const all = logs.data ?? [];
  const pageCount = Math.max(1, Math.ceil(all.length / perPage));
  const visible = all.slice((page - 1) * perPage, page * perPage);

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">Notifications</h1>
        <p className="mt-1 text-sm text-slate-500">
          Every email and WhatsApp attempt, including skipped sends.
        </p>
      </div>

      {logs.isError && <Alert tone="error">{(logs.error as Error).message}</Alert>}

      <Card className="overflow-hidden p-0">
        {logs.isLoading ? (
          <div className="flex items-center gap-3 p-6 text-sm text-slate-500">
            <Spinner /> Loading…
          </div>
        ) : (logs.data ?? []).length === 0 ? (
          <p className="p-6 text-sm text-slate-500">Nothing sent yet.</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="bg-slate-50 text-xs uppercase tracking-wide text-slate-400">
                <tr>
                  <th className="px-4 py-3 font-bold">When</th>
                  <th className="px-4 py-3 font-bold">Channel</th>
                  <th className="px-4 py-3 font-bold">Recipient</th>
                  <th className="px-4 py-3 font-bold">Template</th>
                  <th className="px-4 py-3 font-bold">Status</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {visible.map((row) => (
                  <tr key={row.id}>
                    <td className="whitespace-nowrap px-4 py-3 text-slate-500">
                      {new Date(row.created_at).toLocaleString()}
                    </td>
                    <td className="px-4 py-3 font-semibold text-slate-700">{row.channel}</td>
                    <td className="px-4 py-3 text-slate-600">{row.recipient}</td>
                    <td className="px-4 py-3 font-mono text-xs text-slate-500">{row.template}</td>
                    <td className="px-4 py-3">
                      <Badge tone={tone[row.status] ?? 'slate'}>{row.status}</Badge>
                      {row.error && <p className="mt-1 text-[11px] text-rose-500">{row.error}</p>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      {pageCount > 1 && (
        <div className="flex flex-wrap items-center justify-between gap-3 text-sm text-slate-500">
          <span>
            Page {page} of {pageCount} · {all.length} notifications
          </span>
          <div className="flex gap-2">
            <Button
              variant="secondary"
              size="sm"
              disabled={page === 1}
              onClick={() => setPage((current) => Math.max(1, current - 1))}
            >
              Previous
            </Button>
            <Button
              variant="secondary"
              size="sm"
              disabled={page === pageCount}
              onClick={() => setPage((current) => Math.min(pageCount, current + 1))}
            >
              Next
            </Button>
          </div>
        </div>
      )}
    </div>
  );
}
