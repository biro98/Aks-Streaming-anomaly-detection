import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import { App } from "./App";

/* ─── Mock fetch with realistic API responses ─── */

const mockStatus = {
  eventsPerSecond: 42.5,
  anomalyRate: 3.2,
  totalAnomalies: 128,
  totalEvents: 4000,
  consumerLag: 0,
  modelVersion: "v20260401-abc1234",
  networkMode: "public",
  domainMode: "manufacturing",
  recentAlerts: [
    {
      alert_time: "2026-04-01T12:00:00Z",
      entity: "machine-007",
      anomaly_score: 0.85,
      anomaly_label: "anomaly",
      reason_codes: ["temp_high"],
    },
  ],
};

const mockTimeseries = [
  { time: "2026-04-01T12:00:00Z", eventsPerSecond: 40, anomalyRate: 2.0, anomalyCount: 5, avgScore: 0.3, maxScore: 0.9 },
  { time: "2026-04-01T12:00:10Z", eventsPerSecond: 45, anomalyRate: 3.5, anomalyCount: 8, avgScore: 0.4, maxScore: 0.95 },
];

const mockScores = [
  { ts: "2026-04-01T12:00:05Z", score: 0.85, label: "anomaly", domain: "manufacturing", features: { temperature: 95.0, pressure: 32.0 } },
  { ts: "2026-04-01T12:00:06Z", score: 0.2, label: "normal", domain: "manufacturing", features: { temperature: 45.0, pressure: 14.0 } },
];

function mockFetchSuccess() {
  vi.spyOn(globalThis, "fetch").mockImplementation(async (url: string | URL | Request) => {
    const path = typeof url === "string" ? url : url.toString();
    if (path.includes("/api/status")) return new Response(JSON.stringify(mockStatus), { status: 200 });
    if (path.includes("/api/scores/timeseries")) return new Response(JSON.stringify(mockTimeseries), { status: 200 });
    if (path.includes("/api/scores/recent")) return new Response(JSON.stringify(mockScores), { status: 200 });
    return new Response("", { status: 404 });
  });
}

function mockFetchFailure() {
  vi.spyOn(globalThis, "fetch").mockRejectedValue(new Error("Network error"));
}

beforeEach(() => {
  vi.restoreAllMocks();
});

/* ─── Recharts renders <canvas> internally; stub ResizeObserver ─── */
class FakeResizeObserver {
  observe() {}
  unobserve() {}
  disconnect() {}
}
vi.stubGlobal("ResizeObserver", FakeResizeObserver);

/* ─── Tests ─── */

describe("App", () => {
  it("renders the header with app title", async () => {
    mockFetchSuccess();
    render(<App />);
    expect(screen.getByText("AKS Anomaly Detection")).toBeInTheDocument();
    expect(screen.getByText("Real-time streaming analytics")).toBeInTheDocument();
  });

  it("shows KPI cards after successful API fetch", async () => {
    mockFetchSuccess();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("42.5")).toBeInTheDocument();
    });
    expect(screen.getByText("Events / sec")).toBeInTheDocument();
    expect(screen.getAllByText("Anomaly Rate").length).toBeGreaterThanOrEqual(1);
  });

  it("shows connected indicator when API responds", async () => {
    mockFetchSuccess();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("Live")).toBeInTheDocument();
    });
  });

  it("shows disconnected state when API fails", async () => {
    mockFetchFailure();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("Disconnected")).toBeInTheDocument();
    });
  });

  it("renders all seven chart panels", async () => {
    mockFetchSuccess();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("Event Throughput")).toBeInTheDocument();
    });
    expect(screen.getAllByText("Anomaly Rate").length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText("Anomaly Score Timeline")).toBeInTheDocument();
    expect(screen.getByText("Score Distribution")).toBeInTheDocument();
    expect(screen.getByText("Top Contributing Features")).toBeInTheDocument();
    expect(screen.getByText("Anomaly Count")).toBeInTheDocument();
    expect(screen.getByText("Score Trends")).toBeInTheDocument();
  });

  it("displays status pills with domain and network mode", async () => {
    mockFetchSuccess();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("manufacturing")).toBeInTheDocument();
    });
    expect(screen.getByText("public")).toBeInTheDocument();
  });

  it("renders the alert table with recent alerts", async () => {
    mockFetchSuccess();
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("machine-007")).toBeInTheDocument();
    });
    expect(screen.getByText("temp_high")).toBeInTheDocument();
  });
});
