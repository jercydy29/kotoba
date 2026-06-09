import { randomUUID } from "crypto";

const instanceStartedAt = Date.now();
let observedRequestCount = 0;

function elapsedMs(startedAt) {
  return Math.round((performance.now() - startedAt) * 100) / 100;
}

function defaultOutcome(status) {
  if (status >= 500) return "server_error";
  if (status >= 400) return "client_error";
  return "success";
}

export function beginRequestTiming(req, res, operation) {
  const timing = {
    operation,
    requestId: randomUUID(),
    startedAt: performance.now(),
    instanceFirstRequest: observedRequestCount === 0,
    instanceAgeMs: Date.now() - instanceStartedAt,
    processUptimeMs: Math.round(process.uptime() * 1000),
    timings: {},
    metadata: {},
    finished: false,
  };
  observedRequestCount += 1;
  req.apiTiming = timing;
  res.setHeader("X-Request-ID", timing.requestId);
  return timing;
}

export function startTiming() {
  return performance.now();
}

export function recordTiming(req, name, startedAt) {
  if (!req?.apiTiming) return;
  req.apiTiming.timings[name] = elapsedMs(startedAt);
}

export function setTimingMetadata(req, metadata) {
  if (!req?.apiTiming) return;
  Object.assign(req.apiTiming.metadata, metadata);
}

export function finishRequestTiming(req, res, details = {}) {
  const timing = req.apiTiming;
  if (!timing || timing.finished) return;
  timing.finished = true;
  timing.timings.total_ms = elapsedMs(timing.startedAt);

  const status = details.status || res.statusCode || 200;
  const payload = {
    event: "api_timing",
    operation: timing.operation,
    requestId: timing.requestId,
    status,
    outcome: details.outcome || defaultOutcome(status),
    instanceFirstRequest: timing.instanceFirstRequest,
    instanceAgeMs: timing.instanceAgeMs,
    processUptimeMs: timing.processUptimeMs,
    region: process.env.VERCEL_REGION || null,
    timings: timing.timings,
    ...timing.metadata,
    ...details.metadata,
  };

  const testSink = globalThis.__apiTimingTestSink;
  if (typeof testSink === "function") {
    testSink(payload);
  } else {
    console.log(JSON.stringify(payload));
  }
}
