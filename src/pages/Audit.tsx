import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';
import { Alert, Card, Spinner } from '@/components/ui';

interface AuditRow {
  id: number;
  actor_role: string | null;
  action: string;
  entity: string;
  entity_id: string | null;
  created_at: string;
}

export default function Audit() {
  const logs = useQuery({
    queryKey: ['audit', 'recent'],
    queryFn: async (): Promise<AuditRow[]> => {
      const { data, error } = await supabase
        .from('audit_logs')
        .select('id, actor_role, action, entity, entity_id, created_at')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) throw error;
      return (data ?? []) as AuditRow[];
    },
  });

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">Audit log</h1>
        <p className="mt-1 text-sm text-slate-500">
          Append-only. Written by database triggers; no client can insert, edit or delete a row.
        </p>
      </div>

      {logs.isError && (
        <Alert tone="error" title="Could not load the audit log">
          {(logs.error as Error).message}
        </Alert>
      )}

      <Card className="overflow-hidden p-0">
        {logs.isLoading ? (
          <div className="flex items-center gap-3 p-6 text-sm text-slate-500">
            <Spinner /> Loading…
          </div>
        ) : logs.data && logs.data.length > 0 ? (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="bg-slate-50 text-xs uppercase tracking-wide text-slate-400">
                <tr>
                  <th className="px-4 py-3 font-bold">When</th>
                  <th className="px-4 py-3 font-bold">Actor</th>
                  <th className="px-4 py-3 font-bold">Action</th>
                  <th className="px-4 py-3 font-bold">Entity</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {logs.data.map((row) => (
                  <tr key={row.id}>
                    <td className="whitespace-nowrap px-4 py-3 text-slate-500">
                      {new Date(row.created_at).toLocaleString()}
                    </td>
                    <td className="px-4 py-3 font-medium text-slate-700">
                      {row.actor_role ?? 'system'}
                    </td>
                    <td className="px-4 py-3 font-mono text-xs uppercase text-slate-600">
                      {row.action}
                    </td>
                    <td className="px-4 py-3 text-slate-600">
                      {row.entity}
                      {row.entity_id ? (
                        <span className="ml-2 font-mono text-xs text-slate-400">
                          {row.entity_id.slice(0, 8)}
                        </span>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <p className="p-6 text-sm text-slate-500">No audit entries yet.</p>
        )}
      </Card>
    </div>
  );
}
