// Server-side only. Never expose the REST token to Flutter or browser code.
import { Redis } from "@upstash/redis";
import { Ratelimit } from "@upstash/ratelimit";

if (!process.env.UPSTASH_REDIS_REST_URL || !process.env.UPSTASH_REDIS_REST_TOKEN) {
  throw new Error("Missing Upstash Redis REST credentials");
}

export const redis = Redis.fromEnv({ enableTelemetry: false });

// Use an opaque identifier, never a phone number or an email address.
export function createRateLimiter(scope: string, requestsPerMinute: number) {
  if (!/^[a-z0-9_-]+$/.test(scope) || !Number.isSafeInteger(requestsPerMinute) || requestsPerMinute < 1) {
    throw new RangeError("Invalid rate limiter scope or limit");
  }
  return new Ratelimit({
    redis,
    limiter: Ratelimit.slidingWindow(requestsPerMinute, "1 m"),
    prefix: `minprof:ratelimit:${scope}`,
    analytics: false,
    timeout: 0,
  });
}
