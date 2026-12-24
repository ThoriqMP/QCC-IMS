import { serve } from '@hono/node-server';
import { app } from './app.js';
import { getEnv } from './config/env.js';

const env = getEnv();
console.log(`QCC-IMS API berjalan di http://localhost:${env.PORT}`);
serve({
  fetch: app.fetch,
  port: env.PORT,
});
