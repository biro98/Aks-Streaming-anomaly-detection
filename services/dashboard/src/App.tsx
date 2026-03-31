import { useEffect, useState, useCallback } from "react";
import {
  AreaChart, Area, BarChart, Bar, LineChart, Line,
  XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer, Legend,
  ScatterChart, Scatter, Cell,
} from "recharts";

/* ─── Types ─────────────────────────────────────────── */
interface SystemStatus {
  eventsPerSecond: number;
  anomalyRate: number;
  totalAnomalies: number;
  totalEvents: number;
  consumerLag: number;
  modelVersion: string;
  networkMode: string;
  domainMode: string;
  recentAlerts: Alert[];
}

interface Alert {
  alert_time: string;
  entity: string;
  anomaly_score: number;
  anomaly_label: string;
  reason_codes: string[];
}

interface TimeseriesBucket {
  time: string;
  eventsPerSecond: number;
  anomalyRate: number;
  anomalyCount: number;
  avgScore: number;
  maxScore: number;
}

interface ScoreEvent {
  ts: string;
  score: number;
  label: string;
  domain: string;
  features: Record<string, number>;
}

/* ─── Colors ────────────────────────────────────────── */
const C = {
  bg: "#0b0e11",
  surface: "#141619",
  surfaceAlt: "#1a1d21",
  border: "#2a2d31",
  text: "#e6e8eb",
  textDim: "#7c8088",
  blue: "#3b82f6",
  green: "#22c55e",
  red: "#ef4444",
  orange: "#f59e0b",
  purple: "#a855f7",
  cyan: "#06b6d4",
  gridLine: "#1e2126",
};

/* ─── Init ──────────────────────────────────────────── */
const emptyStatus: SystemStatus = {
  eventsPerSecond: 0,
  anomalyRate: 0,
  totalAnomalies: 0,
  totalEvents: 0,
  consumerLag: 0,
  modelVersion: "—",
  networkMode: "—",
  domainMode: "—",
  recentAlerts: [],
};

export function App() {
  const [status, setStatus] = useState<SystemStatus>(emptyStatus);
  const [timeseries, setTimeseries] = useState<TimeseriesBucket[]>([]);
  const [scores, setScores] = useState<ScoreEvent[]>([]);
  const [connected, setConnected] = useState(false);
  const [lastUpdate, setLastUpdate] = useState<Date | null>(null);

  const fetchAll = useCallback(async () => {
    try {
      const [statusRes, tsRes, scoresRes] = await Promise.all([
        fetch("/api/status"),
        fetch("/api/scores/timeseries?minutes=5&bucket_seconds=10"),
        fetch("/api/scores/recent?minutes=5"),
      ]);
      if (statusRes.ok) {
        setStatus(await statusRes.json());
        setConnected(true);
        setLastUpdate(new Date());
      }
      if (tsRes.ok) setTimeseries(await tsRes.json());
      if (scoresRes.ok) setScores(await scoresRes.json());
    } catch {
      setConnected(false);
    }
  }, []);

  useEffect(() => {
    fetchAll();
    const id = setInterval(fetchAll, 3000);
    return () => clearInterval(id);
  }, [fetchAll]);

  const scoreDistribution = deriveScoreDistribution(scores);
  const featureHeatmap = deriveTopFeatures(scores);
  const scatterData = scores.slice(-200).map(e => ({
    x: new Date(e.ts).getTime(),
    y: e.score,
    label: e.label,
    ts: e.ts,
    domain: e.domain,
  }));

  return (
    <div style={{ background: C.bg, color: C.text, minHeight: "100vh", fontFamily: "'Inter', system-ui, -apple-system, sans-serif" }}>
      {/* ─── Header ──────────────────────────────── */}
      <header style={{
        background: C.surface,
        borderBottom: `1px solid ${C.border}`,
        padding: "12px 24px",
        display: "flex",
        alignItems: "center",
        justifyContent: "space-between",
      }}>
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <div style={{
            width: 32, height: 32, borderRadius: 6,
            background: `linear-gradient(135deg, ${C.blue}, ${C.purple})`,
            display: "flex", alignItems: "center", justifyContent: "center",
            fontSize: 16, fontWeight: 700,
          }}>A</div>
          <div>
            <div style={{ fontWeight: 600, fontSize: 15 }}>AKS Anomaly Detection</div>
            <div style={{ fontSize: 11, color: C.textDim }}>Real-time streaming analytics</div>
          </div>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
          <StatusPill label={status.domainMode} color={C.blue} />
          <StatusPill label={status.networkMode} color={status.networkMode === "private" ? C.orange : C.green} />
          <StatusPill label={status.modelVersion} color={C.purple} />
          <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <div style={{
              width: 8, height: 8, borderRadius: "50%",
              background: connected ? C.green : C.red,
              boxShadow: connected ? `0 0 6px ${C.green}` : `0 0 6px ${C.red}`,
            }} />
            <span style={{ fontSize: 12, color: C.textDim }}>
              {connected ? "Live" : "Disconnected"}
            </span>
          </div>
          {lastUpdate && (
            <span style={{ fontSize: 11, color: C.textDim }}>
              {lastUpdate.toLocaleTimeString()}
            </span>
          )}
        </div>
      </header>

      <div style={{ padding: "16px 24px", maxWidth: 1440, margin: "0 auto" }}>
        {/* ─── KPI Row ───────────────────────────── */}
        <div style={{ display: "grid", gridTemplateColumns: "repeat(4, 1fr)", gap: 12, marginBottom: 16 }}>
          <KpiCard title="Events / sec" value={status.eventsPerSecond.toFixed(1)} color={C.cyan} subtitle={`${status.totalEvents} total (5m)`} />
          <KpiCard title="Anomaly Rate" value={`${(status.anomalyRate * 100).toFixed(2)}%`} color={status.anomalyRate > 0.1 ? C.red : C.green} subtitle={status.anomalyRate > 0.1 ? "Above threshold" : "Normal range"} />
          <KpiCard title="Anomalies" value={String(status.totalAnomalies)} color={status.totalAnomalies > 0 ? C.orange : C.green} subtitle="Last 5 minutes" />
          <KpiCard title="Active Alerts" value={String(status.recentAlerts.length)} color={status.recentAlerts.length > 0 ? C.red : C.green} subtitle="Deduplicated" />
        </div>

        {/* ─── Row 1: Throughput + Anomaly rate ──── */}
        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12, marginBottom: 12 }}>
          <Panel title="Event Throughput" subtitle="Events per second (10s buckets)">
            <ResponsiveContainer width="100%" height={220}>
              <AreaChart data={timeseries}>
                <defs>
                  <linearGradient id="gThroughput" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor={C.blue} stopOpacity={0.3} />
                    <stop offset="95%" stopColor={C.blue} stopOpacity={0} />
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="time" tickFormatter={fmtTime} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <YAxis stroke={C.textDim} tick={{ fontSize: 10 }} />
                <Tooltip content={<CustomTooltip />} />
                <Area type="monotone" dataKey="eventsPerSecond" stroke={C.blue} fill="url(#gThroughput)" strokeWidth={2} name="Events/s" />
              </AreaChart>
            </ResponsiveContainer>
          </Panel>

          <Panel title="Anomaly Rate" subtitle="Percentage of anomalous events (10s buckets)">
            <ResponsiveContainer width="100%" height={220}>
              <AreaChart data={timeseries}>
                <defs>
                  <linearGradient id="gAnomaly" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor={C.red} stopOpacity={0.3} />
                    <stop offset="95%" stopColor={C.red} stopOpacity={0} />
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="time" tickFormatter={fmtTime} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <YAxis tickFormatter={(v: number) => `${(v * 100).toFixed(0)}%`} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <Tooltip content={<CustomTooltip percent />} />
                <Area type="monotone" dataKey="anomalyRate" stroke={C.red} fill="url(#gAnomaly)" strokeWidth={2} name="Anomaly %" />
              </AreaChart>
            </ResponsiveContainer>
          </Panel>
        </div>

        {/* ─── Row 2: Score timeline + Distribution ─ */}
        <div style={{ display: "grid", gridTemplateColumns: "2fr 1fr", gap: 12, marginBottom: 12 }}>
          <Panel title="Anomaly Score Timeline" subtitle="Individual scores over time">
            <ResponsiveContainer width="100%" height={220}>
              <ScatterChart>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="x" type="number" tickFormatter={(v: number) => fmtTime(new Date(v).toISOString())} stroke={C.textDim} tick={{ fontSize: 10 }} name="Time" domain={["auto", "auto"]} />
                <YAxis dataKey="y" type="number" domain={[0, 1]} stroke={C.textDim} tick={{ fontSize: 10 }} name="Score" />
                <Tooltip content={<ScoreTooltip />} />
                <Scatter data={scatterData} shape="circle" fillOpacity={0.7}>
                  {scatterData.map((e, i) => (
                    <Cell key={i} fill={e.label !== "normal" ? C.red : C.blue} r={e.label !== "normal" ? 4 : 2} />
                  ))}
                </Scatter>
              </ScatterChart>
            </ResponsiveContainer>
          </Panel>

          <Panel title="Score Distribution" subtitle="Histogram of anomaly scores">
            <ResponsiveContainer width="100%" height={220}>
              <BarChart data={scoreDistribution}>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="range" stroke={C.textDim} tick={{ fontSize: 9 }} />
                <YAxis stroke={C.textDim} tick={{ fontSize: 10 }} />
                <Tooltip content={<CustomTooltip />} />
                <Bar dataKey="count" name="Count">
                  {scoreDistribution.map((d, i) => (
                    <Cell key={i} fill={d.bucket >= 0.5 ? C.red : d.bucket >= 0.3 ? C.orange : C.blue} />
                  ))}
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          </Panel>
        </div>

        {/* ─── Row 3: Feature importance + Anomaly count bar */}
        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12, marginBottom: 12 }}>
          <Panel title="Top Contributing Features" subtitle="Average feature values in anomalous events">
            <ResponsiveContainer width="100%" height={220}>
              <BarChart data={featureHeatmap} layout="vertical">
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis type="number" stroke={C.textDim} tick={{ fontSize: 10 }} />
                <YAxis type="category" dataKey="feature" stroke={C.textDim} tick={{ fontSize: 10 }} width={100} />
                <Tooltip content={<CustomTooltip />} />
                <Bar dataKey="value" fill={C.orange} name="Avg Value" radius={[0, 4, 4, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </Panel>

          <Panel title="Anomaly Count" subtitle="Anomalies per 10-second bucket">
            <ResponsiveContainer width="100%" height={220}>
              <BarChart data={timeseries}>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="time" tickFormatter={fmtTime} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <YAxis stroke={C.textDim} tick={{ fontSize: 10 }} allowDecimals={false} />
                <Tooltip content={<CustomTooltip />} />
                <Bar dataKey="anomalyCount" fill={C.red} name="Anomalies" radius={[2, 2, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </Panel>
        </div>

        {/* ─── Row 4: Avg / Max score line chart ───── */}
        <div style={{ marginBottom: 12 }}>
          <Panel title="Score Trends" subtitle="Average and maximum anomaly score per bucket">
            <ResponsiveContainer width="100%" height={200}>
              <LineChart data={timeseries}>
                <CartesianGrid strokeDasharray="3 3" stroke={C.gridLine} />
                <XAxis dataKey="time" tickFormatter={fmtTime} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <YAxis domain={[0, 1]} stroke={C.textDim} tick={{ fontSize: 10 }} />
                <Tooltip content={<CustomTooltip />} />
                <Legend />
                <Line type="monotone" dataKey="avgScore" stroke={C.cyan} strokeWidth={2} dot={false} name="Avg Score" />
                <Line type="monotone" dataKey="maxScore" stroke={C.red} strokeWidth={2} strokeDasharray="5 3" dot={false} name="Max Score" />
              </LineChart>
            </ResponsiveContainer>
          </Panel>
        </div>

        {/* ─── Alert Table ─────────────────────────── */}
        <Panel title="Recent Alerts" subtitle={`${status.recentAlerts.length} alerts with 5-min dedup cooldown`}>
          {status.recentAlerts.length === 0 ? (
            <div style={{ padding: 24, textAlign: "center", color: C.textDim }}>
              No anomalies detected — system operating normally.
            </div>
          ) : (
            <div style={{ overflowX: "auto" }}>
              <table style={{ width: "100%", borderCollapse: "collapse" }}>
                <thead>
                  <tr>
                    {["Time", "Entity", "Score", "Severity", "Reasons"].map(h => (
                      <th key={h} style={{
                        padding: "8px 12px", textAlign: "left", fontSize: 11,
                        color: C.textDim, textTransform: "uppercase", letterSpacing: 0.5,
                        borderBottom: `1px solid ${C.border}`,
                      }}>{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {status.recentAlerts.map((a, i) => (
                    <tr key={i} style={{ borderBottom: `1px solid ${C.border}` }}>
                      <td style={cellStyle}>{new Date(a.alert_time).toLocaleTimeString()}</td>
                      <td style={cellStyle}>
                        <code style={{ background: C.surfaceAlt, padding: "2px 6px", borderRadius: 3, fontSize: 12 }}>
                          {a.entity}
                        </code>
                      </td>
                      <td style={cellStyle}><ScoreBadge score={a.anomaly_score} /></td>
                      <td style={cellStyle}><SeverityBadge label={a.anomaly_label} score={a.anomaly_score} /></td>
                      <td style={{ ...cellStyle, fontSize: 12, color: C.textDim }}>
                        {a.reason_codes?.join(", ") || "—"}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Panel>
      </div>
    </div>
  );
}

/* ─── Shared Components ──────────────────────────────── */

function StatusPill({ label, color }: { label: string; color: string }) {
  return (
    <span style={{
      fontSize: 11, fontWeight: 600, padding: "3px 8px", borderRadius: 4,
      background: `${color}20`, color, textTransform: "uppercase", letterSpacing: 0.5,
    }}>{label}</span>
  );
}

function KpiCard({ title, value, color, subtitle }: { title: string; value: string; color: string; subtitle: string }) {
  return (
    <div style={{
      background: C.surface, border: `1px solid ${C.border}`, borderRadius: 8,
      padding: "16px 20px", borderLeft: `3px solid ${color}`,
    }}>
      <div style={{ fontSize: 11, color: C.textDim, textTransform: "uppercase", letterSpacing: 0.5, marginBottom: 4 }}>{title}</div>
      <div style={{ fontSize: 28, fontWeight: 700, color }}>{value}</div>
      <div style={{ fontSize: 11, color: C.textDim, marginTop: 2 }}>{subtitle}</div>
    </div>
  );
}

function Panel({ title, subtitle, children }: { title: string; subtitle?: string; children: React.ReactNode }) {
  return (
    <div style={{
      background: C.surface, border: `1px solid ${C.border}`,
      borderRadius: 8, overflow: "hidden",
    }}>
      <div style={{ padding: "12px 16px", borderBottom: `1px solid ${C.border}` }}>
        <div style={{ fontWeight: 600, fontSize: 13 }}>{title}</div>
        {subtitle && <div style={{ fontSize: 11, color: C.textDim, marginTop: 2 }}>{subtitle}</div>}
      </div>
      <div style={{ padding: 12 }}>{children}</div>
    </div>
  );
}

function ScoreBadge({ score }: { score: number }) {
  const bg = score > 0.7 ? C.red : score > 0.4 ? C.orange : C.blue;
  return (
    <span style={{
      fontFamily: "monospace", fontSize: 12, fontWeight: 600,
      padding: "2px 8px", borderRadius: 4,
      background: `${bg}20`, color: bg,
    }}>{score.toFixed(3)}</span>
  );
}

function SeverityBadge({ label, score }: { label: string; score: number }) {
  const severity = score > 0.7 ? "HIGH" : "MEDIUM";
  const color = score > 0.7 ? C.red : C.orange;
  return (
    <span style={{
      fontSize: 10, fontWeight: 700, padding: "2px 8px", borderRadius: 3,
      background: `${color}20`, color, letterSpacing: 0.5,
    }}>{severity} — {label}</span>
  );
}

/* ─── Custom Tooltips ────────────────────────────────── */

function CustomTooltip({ active, payload, label, percent }: any) {
  if (!active || !payload?.length) return null;
  return (
    <div style={{
      background: C.surfaceAlt, border: `1px solid ${C.border}`,
      padding: "8px 12px", borderRadius: 6, fontSize: 12,
    }}>
      <div style={{ color: C.textDim, marginBottom: 4 }}>{typeof label === "string" && label.includes("T") ? fmtTime(label) : label}</div>
      {payload.map((p: any, i: number) => (
        <div key={i} style={{ color: p.color }}>
          {p.name}: {percent ? `${(p.value * 100).toFixed(2)}%` : typeof p.value === "number" ? p.value.toFixed(2) : p.value}
        </div>
      ))}
    </div>
  );
}

function ScoreTooltip({ active, payload }: any) {
  if (!active || !payload?.length) return null;
  const d = payload[0].payload;
  return (
    <div style={{
      background: C.surfaceAlt, border: `1px solid ${C.border}`,
      padding: "8px 12px", borderRadius: 6, fontSize: 12,
    }}>
      <div style={{ color: C.textDim }}>{fmtTime(d.ts)}</div>
      <div>Score: <strong style={{ color: d.label !== "normal" ? C.red : C.blue }}>{d.y.toFixed(4)}</strong></div>
      <div>Label: {d.label}</div>
    </div>
  );
}

/* ─── Helpers ────────────────────────────────────────── */

const cellStyle: React.CSSProperties = { padding: "10px 12px", fontSize: 13, verticalAlign: "middle" };

function fmtTime(iso: string): string {
  try {
    return new Date(iso).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" });
  } catch {
    return iso;
  }
}

function deriveScoreDistribution(scores: ScoreEvent[]): { range: string; count: number; bucket: number }[] {
  const buckets = [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9];
  const counts = buckets.map(() => 0);
  for (const s of scores) {
    const idx = Math.min(Math.floor(s.score * 10), 9);
    counts[idx]++;
  }
  return buckets.map((b, i) => ({
    range: `${(b * 100).toFixed(0)}-${((b + 0.1) * 100).toFixed(0)}%`,
    count: counts[i],
    bucket: b,
  }));
}

function deriveTopFeatures(scores: ScoreEvent[]): { feature: string; value: number }[] {
  const anomalies = scores.filter(s => s.label !== "normal");
  if (anomalies.length === 0) return [];
  const sums: Record<string, number> = {};
  const counts: Record<string, number> = {};
  for (const a of anomalies) {
    for (const [k, v] of Object.entries(a.features || {})) {
      sums[k] = (sums[k] || 0) + Math.abs(v);
      counts[k] = (counts[k] || 0) + 1;
    }
  }
  return Object.entries(sums)
    .map(([feature, sum]) => ({ feature, value: Math.round((sum / counts[feature]) * 100) / 100 }))
    .sort((a, b) => b.value - a.value)
    .slice(0, 8);
}
