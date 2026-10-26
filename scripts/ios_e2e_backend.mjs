// Disposable, loopback-only backend for native iOS E2E. Never deploy this file.
import { createServer } from 'node:http';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { loadConfig } from '../../pillnotebackend/src/config.js';
import { createRepository, openDatabase } from '../../pillnotebackend/src/database.js';
import { createApp } from '../../pillnotebackend/src/app.js';

const directory = mkdtempSync(join(tmpdir(), 'pillnote-ios-e2e-'));
const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const config = loadConfig({
  NODE_ENV: 'test', DATABASE_PATH: join(directory, 'test.sqlite'),
  JWT_SECRET: 'isolated-ios-e2e-secret-at-least-thirty-two-characters',
  DATA_ENCRYPTION_KEY_BASE64: Buffer.alloc(32, 19).toString('base64'),
  MFDS_SERVICE_KEY: 'ios-e2e-fixture', PHARMACY_SERVICE_KEY: 'ios-e2e-fixture',
  RATE_LIMIT_MAX: '10000', AUTH_RATE_LIMIT_MAX: '10000',
  EMAIL_CODE_COOLDOWN_SECONDS: '1',
  FCM_PROJECT_ID: 'ios-e2e-fixture', FCM_CLIENT_EMAIL: 'fixture@example.com',
  FCM_PRIVATE_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }),
});
const repository = createRepository(openDatabase(config.databasePath));
const deliveries = [];
const requests = [];
const json = (value) => new Response(JSON.stringify(value), {
  headers: { 'content-type': 'application/json' },
});
const app = createApp({ config, repository, fetchImpl: async (input, options) => {
  const url = new URL(input);
  if (url.hostname === 'oauth2.googleapis.com') {
    return json({ access_token: 'fixture-oauth-access-token', expires_in: 3600 });
  }
  if (url.hostname === 'fcm.googleapis.com') {
    deliveries.push(JSON.parse(options.body).message);
    return json({ name: `projects/ios-e2e-fixture/messages/${deliveries.length}` });
  }
  if (url.pathname.includes('pharmacyInfoService')) {
    return json({ response: { header: { resultCode: '00' }, body: {
      totalCount: 1, items: { item: [{ ykiho: 'e2e-pharmacy',
        yadmNm: 'E2E 테스트약국', addr: '서울특별시 E2E로 1',
        telno: '02-0000-0000', YPos: '37.5665', XPos: '126.9780' }] },
    } } });
  }
  if (url.pathname.includes('DrbEasyDrugInfoService')) {
    return json({ body: { totalCount: 1, items: [{ itemSeq: '200000001',
      itemName: 'E2E 검색약', entpName: 'E2E 제약',
      efcyQesitm: 'E2E 효능 안내', useMethodQesitm: 'E2E 복용 안내' }] } });
  }
  if (url.hostname === 'apis.data.go.kr') {
    const empty = url.searchParams.get('item_name')?.includes('없는약');
    return json({ header: { resultCode: '00' }, body: { totalCount: empty ? 0 : 1,
      items: empty ? [] : [{ ITEM_SEQ: '200000001', ITEM_NAME: 'E2E 검색약',
        ENTP_NAME: 'E2E 제약', DRUG_SHAPE: '원형', PRINT_FRONT: 'E2E' }] } });
  }
  throw new Error(`Unexpected provider in isolated E2E: ${url.hostname}`);
} });

const server = createServer(async (request, response) => {
  const url = new URL(request.url, 'http://127.0.0.1');
  const reply = (status, value) => {
    response.writeHead(status, { 'content-type': 'application/json' });
    response.end(JSON.stringify(value));
  };
  if (url.pathname.startsWith('/__e2e/')) {
    if (request.headers['x-e2e-control'] !== 'pillnote-ios-e2e-local') {
      reply(403, { error: 'Test control token required' });
      return;
    }
    if (url.pathname === '/__e2e/state' && request.method === 'GET') {
      reply(200, {
        alerts: repository.db.prepare('SELECT user_id, event_key, status FROM guardian_alerts').all(),
        deliveries,
        devices: repository.db.prepare('SELECT user_id, device_id, platform FROM push_devices').all(),
        requests,
      });
      return;
    }
    if (url.pathname === '/__e2e/cron' && request.method === 'POST') {
      let body = '';
      for await (const chunk of request) body += chunk;
      const { scheduledAt } = JSON.parse(body);
      reply(200, await app.runMissedDoseChecks({ scheduledAt: Date.parse(scheduledAt) }));
      return;
    }
    reply(404, { error: 'Unknown test control route' });
    return;
  }
  response.on('finish', () => requests.push({ method: request.method,
    path: url.pathname, status: response.statusCode }));
  await app.handler(request, response);
});
server.listen(Number(process.env.E2E_PORT ?? 18080), '127.0.0.1', () => {
  console.log(`PILLNOTE_IOS_E2E_BACKEND http://127.0.0.1:${server.address().port}`);
});
for (const signal of ['SIGTERM', 'SIGINT']) process.on(signal, () => {
  server.close(() => {
    repository.close();
    rmSync(directory, { recursive: true, force: true });
    process.exit(0);
  });
});
