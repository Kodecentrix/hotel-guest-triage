// k6 load test for the guest message API.
//
// Run:
//   k6 run -e BASE_URL=https://abc123.execute-api.us-east-1.amazonaws.com -e PROFILE=baseline tests/load/k6-checkin.js
//   PROFILE = baseline | peak | spike
//
// k6 only measures how fast the API ACCEPTS messages (should stay fast even under load).
// The real guest experience (time to first response) is measured by the worker
// and shown on the CloudWatch dashboard. Watch the dashboard while this runs.
//
// Cost note: every message calls Bedrock once or twice. Start with baseline,
// check your bill and the budget alarm, then go bigger.

import http from 'k6/http';
import { check } from 'k6';

const BASE_URL = __ENV.BASE_URL;
const PROFILE = __ENV.PROFILE || 'baseline';

const profiles = {
  // Normal day: 1 message per second for 5 minutes.
  baseline: {
    executor: 'constant-arrival-rate',
    rate: 1, timeUnit: '1s', duration: '5m',
    preAllocatedVUs: 10, maxVUs: 50,
  },
  // Busy check-in: 5x normal for 10 minutes.
  peak: {
    executor: 'constant-arrival-rate',
    rate: 5, timeUnit: '1s', duration: '10m',
    preAllocatedVUs: 20, maxVUs: 100,
  },
  // Tour bus arrives: jump from 1 to 10 per second in 30 seconds, hold, then calm down.
  spike: {
    executor: 'ramping-arrival-rate',
    startRate: 1, timeUnit: '1s',
    preAllocatedVUs: 30, maxVUs: 200,
    stages: [
      { target: 1, duration: '1m' },
      { target: 10, duration: '30s' },
      { target: 10, duration: '8m' },
      { target: 1, duration: '30s' },
    ],
  },
};

export const options = {
  scenarios: { checkin: profiles[PROFILE] },
  thresholds: {
    http_req_failed: ['rate<0.01'],   // under 1% errors
    http_req_duration: ['p(95)<500'], // intake must accept within 500 ms at p95
  },
};

const messages = [
  'What time is breakfast served?',
  'What is the Wi-Fi password?',
  'Is there parking for guests?',
  'What time does the pool close?',
  'Can I get a late checkout tomorrow?',
  'I was charged twice. Please refund one charge.',
  'The air conditioning in my room is not working',
  'Can I get an extra pillow?',
  'Do you have an airport shuttle?',
  'Please extend my stay by one night',
];

export default function () {
  const body = JSON.stringify({
    guest_name: 'Load Test',
    room: String(100 + Math.floor(Math.random() * 300)),
    message: messages[Math.floor(Math.random() * messages.length)],
  });
  const res = http.post(`${BASE_URL}/messages`, body, { headers: { 'Content-Type': 'application/json' } });
  check(res, { 'accepted (202)': (r) => r.status === 202 });
}
