import { useEffect, useMemo, useState } from 'react';
import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  BarChart3,
  CheckCircle2,
  Clock3,
  Copy,
  Download,
  KeyRound,
  Power,
  RefreshCw,
  Search,
  Wallet,
  XCircle,
} from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { useCurrentSession } from '@/hooks/usePortal';
import { Alert, Badge, Button, Card, Field, Input, Spinner } from '@/components/ui';
import { Flash, type FlashMessage } from '@/components/ui/Flash';
import { cn } from '@/lib/cn';

type PinStatus = 'ACTIVE' | 'USED' | 'INACTIVE';

interface PinRow {
  id: string;
  session_id: string;
  batch_id: string | null;
  code_hint: string | null;
  status: PinStatus;
  use_count: number;
  max_uses: number;
  assigned_to: string | null;
  assigned_email: string | null;
  created_at: string;
  used_at: string | null;
  revoked_at: string | null;
}

interface PinStats {
  session_id: string | null;
  generated: number;
  active: number;
  used: number;
  inactive: number;
  uses: number;
  batches: number;
  sold: number;
  revenue: number;
}

function naira(value: number | undefined): string {
  return new Intl.NumberFormat('en-NG', {
    style: 'currency',
    currency: 'NGN',
    maximumFractionDigits: 0,
  }).format(value ?? 0);
}

function when(value: string | null): string {
  if (!value) return '—';
  return new Date(value).toLocaleString('en-NG', {
    dateStyle: 'medium',
    timeStyle: 'short',
  });
}

function statusTone(status: PinStatus): 'green' | 'blue' | 'slate' {
  if (status === 'ACTIVE') return 'green';
  if (status === 'USED') return 'blue';
  return 'slate';
}

function StatCard({
  label,
  value,
  icon: Icon,
  tone,
}: {
  label: string;
  value: string | number;
  icon: typeof KeyRound;
  tone: string;
}) {
  return (
    <Card className="flex items-center gap-3 p-4">
      <span className={cn('flex h-10 w-10 shrink-0 items-center justify-center rounded-xl', tone)}>
        <Icon className="h-5 w-5" />
      </span>
      <div className="min-w-0">
        <p className="truncate text-[10px] font-bold uppercase tracking-wide text-slate-400">
          {label}
        </p>
        <p className="mt-0.5 truncate text-lg font-black tabular-nums text-slate-900">{value}</p>
      </div>
    </Card>
  );
}

export default function Pins() {
  const queryClient = useQueryClient();
  const { session } = useCurrentSession();
  const sessionId = session.data?.id ?? null;

  const [count, setCount] = useState(50);
  const [maxUses, setMaxUses] = useState(1);
  const [codes, setCodes] = useState<string[]>([]);
  const [copied, setCopied] = useState(false);
  const [status, setStatus] = useState<'' | PinStatus>('');
  const [search, setSearch] = useState('');
  const [usesDraft, setUsesDraft] = useState<Record<string, string>>({});
  const [flash, setFlash] = useState<FlashMessage | null>(null);

  const stats = useQuery({
    queryKey: ['admin', 'pin-stats', sessionId],
    queryFn: async (): Promise<PinStats> => {
      const { data, error } = await supabase.rpc('admin_pin_stats', {
        p_session: sessionId,
      });
      if (error) throw error;
      return (data ?? {}) as PinStats;
    },
  });

  const pins = useInfiniteQuery({
    queryKey: ['admin', 'pins', sessionId, status, search.trim()],
    initialPageParam: 0,
    queryFn: async ({ pageParam }): Promise<PinRow[]> => {
      const { data, error } = await supabase.rpc('admin_list_pins', {
        p_session: sessionId,
        p_status: status || null,
        p_search: search.trim() || null,
        p_limit: 100,
        p_offset: pageParam,
      });
      if (error) throw error;
      return (data ?? []) as PinRow[];
    },
    getNextPageParam: (lastPage, allPages) =>
      lastPage.length === 100 ? allPages.length * 100 : undefined,
  });

  const rows = useMemo(() => pins.data?.pages.flat() ?? [], [pins.data]);

  // Keep per-row "uses" inputs in sync when new pages arrive.
  useEffect(() => {
    setUsesDraft((current) => {
      const next = { ...current };
      for (const pin of rows) {
        if (next[pin.id] === undefined) next[pin.id] = String(pin.max_uses);
      }
      return next;
    });
  }, [rows]);

  const refresh = () => {
    queryClient.invalidateQueries({ queryKey: ['admin', 'pin-stats'] });
    queryClient.invalidateQueries({ queryKey: ['admin', 'pins'] });
  };

  const generate = useMutation({
    mutationFn: async () => {
      const { data, error } = await supabase.rpc('admin_create_pin_batch', {
        p_count: count,
        p_max_uses: maxUses,
      });
      if (error) throw error;
      return ((data ?? []) as { code: string }[]).map((row) => row.code);
    },
    onSuccess: (rows) => {
      setCodes(rows);
      setFlash({ tone: 'success', text: `${rows.length} card${rows.length === 1 ? '' : 's'} generated.` });
      refresh();
    },
    onError: (error: Error) =>
      setFlash({ tone: 'error', text: error.message || 'Could not generate cards.' }),
  });

  const updatePin = useMutation({
    mutationFn: async ({
      id,
      maxUses: nextUses,
      active,
    }: {
      id: string;
      maxUses?: number;
      active?: boolean;
    }) => {
      const { error } = await supabase.rpc('admin_update_pin', {
        p_pin: id,
        p_max_uses: nextUses ?? null,
        p_active: active ?? null,
      });
      if (error) throw error;
    },
    onSuccess: (_data, variables) => {
      setFlash({
        tone: 'success',
        text: variables.active === false ? 'Card deactivated.' : variables.active === true ? 'Card reactivated.' : 'Uses updated.',
      });
      refresh();
    },
    onError: (error: Error) =>
      setFlash({ tone: 'error', text: error.message || 'Could not update the card.' }),
  });

  function copyAll() {
    navigator.clipboard.writeText(codes.join('\n')).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    });
  }

  function downloadCsv() {
    const body = ['code,uses', ...codes.map((code) => `${code},${maxUses}`)].join('\n');
    const blob = new Blob([body], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `lariken-cards-${Date.now()}.csv`;
    link.click();
    URL.revokeObjectURL(url);
  }

  const statsData = stats.data;
  const soldLabel = useMemo(() => naira(statsData?.revenue), [statsData?.revenue]);

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <Flash message={flash} onDone={() => setFlash(null)} />

      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-black tracking-tight text-plum">Card generation</h1>
          <p className="mt-1 text-sm text-slate-500">
            Generate registration cards, set how many times each can be used, and manage their
            status.
          </p>
        </div>
        <div className="flex items-center gap-2">
          <Badge tone="blue">{session.data?.name ?? 'No current session'}</Badge>
          <Button variant="secondary" size="sm" onClick={refresh} loading={stats.isFetching || pins.isFetching}>
            <RefreshCw className="h-4 w-4" /> Refresh
          </Button>
        </div>
      </div>

      {!sessionId && (
        <Alert tone="warning" title="No current session">
          Open <strong>Sessions</strong> and make one current before generating cards.
        </Alert>
      )}

      {(stats.isError || pins.isError) && (
        <Alert tone="error" title="Could not load card data">
          {(stats.error as Error | null)?.message ?? (pins.error as Error | null)?.message}
        </Alert>
      )}

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
        <StatCard label="Generated" value={statsData?.generated ?? 0} icon={KeyRound} tone="bg-plum/10 text-plum" />
        <StatCard label="Active" value={statsData?.active ?? 0} icon={CheckCircle2} tone="bg-emerald-50 text-emerald-600" />
        <StatCard label="Used up" value={statsData?.used ?? 0} icon={Clock3} tone="bg-blue-50 text-blue-600" />
        <StatCard label="Inactive" value={statsData?.inactive ?? 0} icon={XCircle} tone="bg-slate-100 text-slate-500" />
        <StatCard label="Redemptions" value={statsData?.uses ?? 0} icon={BarChart3} tone="bg-amber-50 text-amber-600" />
        <StatCard label="PIN revenue" value={soldLabel} icon={Wallet} tone="bg-emerald-50 text-emerald-600" />
      </div>

      <Card className="space-y-4">
        <div className="flex flex-wrap items-end gap-4">
          <div className="w-36">
            <Field label="How many?" htmlFor="pin-count">
              <Input
                id="pin-count"
                type="number"
                min={1}
                max={500}
                value={count}
                onChange={(event) => setCount(Number(event.target.value))}
              />
            </Field>
          </div>
          <div className="w-44">
            <Field
              label="Uses per card"
              htmlFor="pin-uses"
              hint="1 = single use; 2+ = reusable"
            >
              <Input
                id="pin-uses"
                type="number"
                min={1}
                max={100}
                value={maxUses}
                onChange={(event) => setMaxUses(Number(event.target.value))}
              />
            </Field>
          </div>
          <Button onClick={() => generate.mutate()} loading={generate.isPending} disabled={!sessionId}>
            <KeyRound className="h-4 w-4" /> Generate cards
          </Button>
        </div>

        {codes.length > 0 && (
          <div className="space-y-4 border-t border-slate-100 pt-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <p className="text-sm font-bold text-slate-900">
                {codes.length} cards generated · {maxUses} use{maxUses === 1 ? '' : 's'} each
              </p>
              <div className="flex gap-2">
                <Button variant="secondary" size="sm" onClick={copyAll}>
                  <Copy className="h-4 w-4" /> {copied ? 'Copied' : 'Copy all'}
                </Button>
                <Button variant="secondary" size="sm" onClick={downloadCsv}>
                  <Download className="h-4 w-4" /> CSV
                </Button>
              </div>
            </div>

            <div className="grid gap-2 rounded-lg bg-slate-50 p-4 font-mono text-sm sm:grid-cols-3">
              {codes.map((code) => (
                <span
                  key={code}
                  className="rounded bg-white px-2 py-1 text-center font-bold tracking-wider"
                >
                  {code}
                </span>
              ))}
            </div>

            <Alert tone="warning" title="Save these now">
              Full codes are shown only once. After you leave this page, support can only see the
              last four characters and the card status.
            </Alert>
          </div>
        )}
      </Card>

      <div className="space-y-3">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h2 className="text-lg font-black text-slate-900">Manage cards</h2>
            <p className="text-sm text-slate-500">
              {rows.length} card{rows.length === 1 ? '' : 's'} shown for this session.
            </p>
          </div>
          <div className="flex w-full flex-wrap items-end gap-2 sm:w-auto">
            <div className="min-w-[8.5rem] flex-1 sm:flex-none">
              <Field label="Status" htmlFor="pin-status">
                <select
                  id="pin-status"
                  className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
                  value={status}
                  onChange={(event) => setStatus(event.target.value as '' | PinStatus)}
                >
                  <option value="">All</option>
                  <option value="ACTIVE">Active</option>
                  <option value="USED">Used up</option>
                  <option value="INACTIVE">Inactive</option>
                </select>
              </Field>
            </div>
            <div className="min-w-[11rem] flex-1 sm:w-64 sm:flex-none">
              <Field label="Search" htmlFor="pin-search">
                <div className="relative">
                  <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
                  <Input
                    id="pin-search"
                    className="pl-9"
                    placeholder="Last 4 or email"
                    value={search}
                    onChange={(event) => setSearch(event.target.value)}
                  />
                </div>
              </Field>
            </div>
          </div>
        </div>

        {pins.isLoading ? (
          <div className="flex items-center gap-3 rounded-2xl border border-slate-200 bg-white p-6 text-sm text-slate-500">
            <Spinner /> Loading cards…
          </div>
        ) : rows.length === 0 ? (
          <Card className="text-center text-sm text-slate-500">
            No cards match this filter.
          </Card>
        ) : (
          <div className="space-y-2">
            {rows.map((pin) => {
              const draft = usesDraft[pin.id] ?? String(pin.max_uses);
              const parsed = Number(draft);
              const canSave =
                Number.isFinite(parsed) &&
                parsed >= 1 &&
                parsed <= 100 &&
                parsed !== pin.max_uses;
              return (
                <Card key={pin.id} className="p-4">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="min-w-0">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="font-mono text-sm font-black tracking-widest text-slate-900">
                          •••• {pin.code_hint ?? '????'}
                        </span>
                        <Badge tone={statusTone(pin.status)}>{pin.status}</Badge>
                        <span className="text-xs font-semibold text-slate-500">
                          {pin.use_count} of {pin.max_uses} use{pin.max_uses === 1 ? '' : 's'}
                        </span>
                      </div>
                      <p className="mt-1 text-xs text-slate-400">
                        Created {when(pin.created_at)}
                        {pin.used_at ? ` · Last used ${when(pin.used_at)}` : ''}
                      </p>
                      <p className="mt-0.5 truncate text-xs text-slate-400">
                        {pin.assigned_email ? `Assigned to ${pin.assigned_email}` : 'Unassigned'}
                        {pin.batch_id ? ` · Batch ${pin.batch_id.slice(0, 8)}` : ''}
                      </p>
                    </div>

                    <div className="flex flex-wrap items-end gap-2">
                      <div className="w-28">
                        <Field label="Uses allowed" htmlFor={`uses-${pin.id}`}>
                          <Input
                            id={`uses-${pin.id}`}
                            type="number"
                            min={Math.max(1, pin.use_count)}
                            max={100}
                            value={draft}
                            onChange={(event) =>
                              setUsesDraft((current) => ({
                                ...current,
                                [pin.id]: event.target.value,
                              }))
                            }
                          />
                        </Field>
                      </div>
                      <Button
                        variant="secondary"
                        size="sm"
                        className="h-11"
                        disabled={!canSave || updatePin.isPending}
                        onClick={() => updatePin.mutate({ id: pin.id, maxUses: parsed })}
                      >
                        Save
                      </Button>
                      {pin.status === 'INACTIVE' ? (
                        <Button
                          variant="secondary"
                          size="sm"
                          className="h-11"
                          disabled={updatePin.isPending}
                          onClick={() => updatePin.mutate({ id: pin.id, active: true })}
                        >
                          <Power className="h-4 w-4" /> Reactivate
                        </Button>
                      ) : (
                        <Button
                          variant="danger"
                          size="sm"
                          className="h-11"
                          disabled={updatePin.isPending}
                          onClick={() => updatePin.mutate({ id: pin.id, active: false })}
                        >
                          <Power className="h-4 w-4" /> Deactivate
                        </Button>
                      )}
                    </div>
                  </div>
                </Card>
              );
            })}
            {pins.hasNextPage && (
              <div className="flex justify-center pt-1">
                <Button
                  variant="secondary"
                  onClick={() => pins.fetchNextPage()}
                  loading={pins.isFetchingNextPage}
                >
                  Load more cards
                </Button>
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
