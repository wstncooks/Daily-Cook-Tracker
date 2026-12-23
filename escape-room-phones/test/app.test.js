import test from 'node:test';
import assert from 'node:assert/strict';
import twilio from 'twilio';
import { createApp, parsePhones } from '../app.js';

const publicUrl = 'https://game.test';
const authToken = 'secret';

async function setup(t) {
  const created = [];
  const hungUp = [];
  const client = {
    calls: Object.assign(
      (sid) => ({ update: async () => { hungUp.push(sid); } }),
      { create: async (o) => { created.push(o); return { sid: `CA${created.length}` }; } },
    ),
  };
  const app = createApp({ client, config: {
    phones: parsePhones('Lab=+15550000001,Vault=+15550000002'),
    publicUrl, authToken, fromNumber: '+15550000000', gmPhone: '+15550000003', gmPassword: 'pw',
  } });
  const server = app.listen(0);
  await new Promise((r) => server.once('listening', r));
  t.after(() => { server.close(); server.closeAllConnections(); });
  const base = `http://127.0.0.1:${server.address().port}`;
  const auth = 'Basic ' + Buffer.from('gm:pw').toString('base64');
  const api = async (path, body) => {
    const res = await fetch(base + '/api' + path, {
      method: body ? 'POST' : 'GET',
      headers: { Authorization: auth, 'Content-Type': 'application/json' },
      body: body && JSON.stringify(body),
    });
    return { status: res.status, body: await res.json() };
  };
  const hook = async (path, params = {}, token = authToken) => {
    const res = await fetch(base + path, {
      method: 'POST',
      headers: { 'X-Twilio-Signature': twilio.getExpectedTwilioSignature(token, publicUrl + path, params) },
      body: new URLSearchParams(params),
    });
    return { status: res.status, text: await res.text() };
  };
  return { base, api, hook, created, hungUp };
}

test('both players hear the notice and must agree before anyone can listen', async (t) => {
  const { api, hook, created } = await setup(t);
  const { body: { id } } = await api('/calls', { a: 0, b: 1 });
  assert.deepEqual(created.map((c) => c.to), ['+15550000001', '+15550000002']);

  const greeting = await hook(`/voice/player?session=${id}&leg=a`);
  assert.match(greeting.text, /game master can listen/);
  assert.doesNotMatch(greeting.text, /<Conference/);

  assert.match((await hook(`/voice/consent?session=${id}&leg=a`, { Digits: '1' })).text, /<Conference/);
  assert.equal((await api(`/calls/${id}/listen`, {})).status, 409);
  assert.doesNotMatch((await hook(`/voice/gm?session=${id}&leg=gm`)).text, /<Conference/);

  await hook(`/voice/consent?session=${id}&leg=b`, { Digits: '1' });
  assert.equal((await api(`/calls/${id}/listen`, {})).status, 200);
  assert.equal(created[2].to, '+15550000003');
  assert.match((await hook(`/voice/gm?session=${id}&leg=gm`)).text, /<Conference[^>]*muted="true"/);
});

test('a player who does not press 1 is not connected', async (t) => {
  const { api, hook } = await setup(t);
  const { body: { id } } = await api('/calls', { a: 0, b: 1 });
  assert.doesNotMatch((await hook(`/voice/consent?session=${id}&leg=a`, { Digits: '2' })).text, /<Conference/);
});

test('one player leaving hangs up the other', async (t) => {
  const { api, hook, hungUp } = await setup(t);
  const { body: { id } } = await api('/calls', { a: 0, b: 1 });
  await hook(`/voice/status?session=${id}&leg=a`, { CallStatus: 'no-answer' });
  assert.deepEqual(hungUp, ['CA2']);
  assert.equal((await api('/state')).body.sessions[0].state, 'ended');
});

test('only two different registered phones, one call at a time', async (t) => {
  const { api } = await setup(t);
  assert.equal((await api('/calls', { a: 0, b: 0 })).status, 400);
  assert.equal((await api('/calls', { a: 0, b: '+15559999999' })).status, 400);
  assert.equal((await api('/calls', { a: 0, b: 1 })).status, 201);
  assert.equal((await api('/calls', { a: 0, b: 1 })).status, 409);
});

test('rejects missing passwords and forged webhooks', async (t) => {
  const { base, hook } = await setup(t);
  assert.equal((await fetch(base + '/api/state')).status, 401);
  assert.equal((await hook('/voice/player?session=x&leg=a', {}, 'wrong')).status, 403);
});
