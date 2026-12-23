import { randomUUID, timingSafeEqual, createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import express from 'express';
import twilio from 'twilio';

const { VoiceResponse } = twilio.twiml;
const OVER = ['completed', 'busy', 'failed', 'no-answer', 'canceled'];

export const NOTICE =
  'This is an escape room game call. You will be connected to another player, ' +
  'and the game master can listen to this call. ' +
  'To agree and join, press 1. Otherwise, hang up.';

export function parsePhones(text = '') {
  return text.split(',').filter((s) => s.trim()).map((entry, id) => {
    const [name, number] = entry.split('=').map((s) => s.trim());
    if (!/^\+[1-9]\d{6,14}$/.test(number ?? '')) {
      throw new Error(`Bad ROOM_PHONES entry "${entry}". Use Name=+15551234567`);
    }
    return { id, name, number };
  });
}

const hash = (s) => createHash('sha256').update(s).digest();

export function createApp({ config, client }) {
  const { phones, publicUrl, authToken, fromNumber, gmPhone, gmPassword } = config;
  const sessions = new Map();
  const app = express();

  const hangUp = (sid) =>
    client.calls(sid).update({ status: 'completed' })
      .catch((err) => console.error('Hang up failed:', err.message));

  function end(session, reason) {
    if (session.state === 'ended') return;
    session.state = 'ended';
    session.reason = reason;
    for (const leg of [...session.legs, session.gm]) {
      if (leg.sid && !OVER.includes(leg.status)) hangUp(leg.sid);
    }
  }

  async function dial(session, leg, to, path) {
    const query = `session=${session.id}&leg=${leg.key}`;
    const call = await client.calls.create({
      to,
      from: fromNumber,
      url: `${publicUrl}/voice/${path}?${query}`,
      statusCallback: `${publicUrl}/voice/status?${query}`,
      statusCallbackEvent: ['ringing', 'answered', 'completed'],
      timeout: 40,
    });
    leg.sid = call.sid;
    // The session may have ended while this call was being created.
    if (session.state === 'ended') hangUp(call.sid);
  }

  const view = (s) => ({
    id: s.id,
    state: s.state,
    reason: s.reason,
    legs: s.legs.map(({ name, status, consentedAt }) => ({ name, status, consentedAt })),
    gm: s.gm.status,
  });

  // ---- Twilio webhooks (signature checked) ----
  const voice = express.Router();
  voice.use(express.urlencoded({ extended: false }));
  voice.use((req, res, next) => {
    const ok = twilio.validateRequest(
      authToken,
      req.get('X-Twilio-Signature') ?? '',
      publicUrl + req.originalUrl,
      req.body ?? {},
    );
    if (!ok) return res.status(403).send('Bad signature');
    req.session = sessions.get(req.query.session);
    req.leg = req.session &&
      [...req.session.legs, req.session.gm].find((l) => l.key === req.query.leg);
    next();
  });

  const reply = (res, twiml) => res.type('text/xml').send(twiml.toString());
  const goodbye = (res, text) => {
    const twiml = new VoiceResponse();
    twiml.say(text);
    twiml.hangup();
    reply(res, twiml);
  };
  const isPlayer = (req) => req.leg && req.leg !== req.session.gm;

  voice.post('/player', (req, res) => {
    if (!isPlayer(req) || req.session.state === 'ended') return goodbye(res, 'This game call has ended.');
    const twiml = new VoiceResponse();
    const gather = twiml.gather({
      numDigits: 1,
      timeout: 10,
      action: `${publicUrl}/voice/consent?session=${req.session.id}&leg=${req.leg.key}`,
    });
    gather.say({ loop: 2 }, NOTICE);
    twiml.say('No answer received. Goodbye.');
    twiml.hangup();
    reply(res, twiml);
  });

  voice.post('/consent', (req, res) => {
    const { session, leg } = req;
    if (!isPlayer(req) || session.state === 'ended') return goodbye(res, 'This game call has ended.');
    if (req.body.Digits !== '1') return goodbye(res, 'Okay, you will not be connected. Goodbye.');
    leg.consentedAt ??= new Date().toISOString();
    if (session.legs.every((l) => l.consentedAt)) session.state = 'live';
    const twiml = new VoiceResponse();
    twiml.say('Thank you. Connecting you now.');
    twiml.dial().conference({ beep: 'false', endConferenceOnExit: true, maxParticipants: 3 }, session.id);
    reply(res, twiml);
  });

  voice.post('/gm', (req, res) => {
    const { session, leg } = req;
    if (!session || leg !== session.gm || session.state !== 'live') return goodbye(res, 'That call has ended.');
    const twiml = new VoiceResponse();
    twiml.dial().conference(
      { muted: true, beep: 'false', startConferenceOnEnter: false, endConferenceOnExit: false },
      session.id,
    );
    reply(res, twiml);
  });

  voice.post('/status', (req, res) => {
    const { session, leg } = req;
    if (leg) {
      leg.status = req.body.CallStatus;
      if (OVER.includes(leg.status) && leg !== session.gm) end(session, `${leg.name}: ${leg.status}`);
    }
    res.sendStatus(204);
  });
  app.use('/voice', voice);

  // ---- Control panel (password protected) ----
  app.use((req, res, next) => {
    const [scheme, value = ''] = (req.get('Authorization') ?? '').split(' ');
    const decoded = Buffer.from(value, 'base64').toString();
    const given = decoded.slice(decoded.indexOf(':') + 1);
    if (scheme === 'Basic' && timingSafeEqual(hash(given), hash(gmPassword))) return next();
    res.set('WWW-Authenticate', 'Basic realm="Game master"').status(401).send('Password required');
  });
  app.use(express.static(fileURLToPath(new URL('./public', import.meta.url))));
  app.use('/api', express.json(), (req, res, next) => {
    // Requiring JSON stops other websites from submitting forms to this API.
    if (req.method === 'POST' && !req.is('application/json')) return res.status(415).json({ error: 'JSON only' });
    next();
  });

  app.get('/api/state', (req, res) => {
    res.json({
      phones: phones.map(({ id, name }) => ({ id, name })),
      sessions: [...sessions.values()].reverse().slice(0, 10).map(view),
    });
  });

  app.post('/api/calls', async (req, res) => {
    const picked = [req.body?.a, req.body?.b].map((id) => phones.find((p) => p.id === id));
    if (picked.includes(undefined) || picked[0] === picked[1]) {
      return res.status(400).json({ error: 'Pick two different room phones.' });
    }
    const busy = [...sessions.values()].some(
      (s) => s.state !== 'ended' && s.legs.some((l) => picked.some((p) => p.id === l.phoneId)),
    );
    if (busy) return res.status(409).json({ error: 'One of those phones is already in a call.' });

    const session = {
      id: randomUUID(),
      state: 'ringing',
      legs: picked.map((p, i) => ({ key: 'ab'[i], phoneId: p.id, name: p.name, status: 'queued' })),
      gm: { key: 'gm', status: null },
    };
    sessions.set(session.id, session);
    const results = await Promise.allSettled(
      session.legs.map((leg, i) => dial(session, leg, picked[i].number, 'player')),
    );
    const failed = results.find((r) => r.status === 'rejected');
    if (failed) {
      end(session, failed.reason.message);
      return res.status(502).json({ error: `Twilio: ${failed.reason.message}` });
    }
    res.status(201).json(view(session));
  });

  app.post('/api/calls/:id/listen', async (req, res) => {
    const session = sessions.get(req.params.id);
    if (session?.state !== 'live') {
      return res.status(409).json({ error: 'You can listen once both players have pressed 1.' });
    }
    if (session.gm.status && !OVER.includes(session.gm.status)) {
      return res.status(409).json({ error: 'Your phone is already connected or ringing.' });
    }
    session.gm = { key: 'gm', status: 'queued' };
    try {
      await dial(session, session.gm, gmPhone, 'gm');
      res.json(view(session));
    } catch (err) {
      session.gm.status = 'failed';
      res.status(502).json({ error: `Twilio: ${err.message}` });
    }
  });

  app.post('/api/calls/:id/end', (req, res) => {
    const session = sessions.get(req.params.id);
    if (!session) return res.status(404).json({ error: 'No such call.' });
    end(session, 'Ended by game master');
    res.json(view(session));
  });

  return app;
}
