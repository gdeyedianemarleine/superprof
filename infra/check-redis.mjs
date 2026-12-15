import assert from "node:assert/strict";
import { redis, createRateLimiter } from "../lib/redis.ts";

assert.throws(() => createRateLimiter("invalid:scope", 1), RangeError);
assert.throws(() => createRateLimiter("check", 0), RangeError);
assert.equal(typeof createRateLimiter("check", 1).limit, "function");
assert.equal(await redis.ping(), "PONG");
console.log("Upstash Redis PING succeeded.");
