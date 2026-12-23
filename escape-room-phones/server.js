import twilio from 'twilio';
import { createApp, parsePhones } from './app.js';

const env = process.env;
const required = ['TWILIO_ACCOUNT_SID', 'TWILIO_AUTH_TOKEN', 'TWILIO_NUMBER', 'PUBLIC_URL', 'ROOM_PHONES', 'GM_PHONE', 'GM_PASSWORD'];
const missing = required.filter((k) => !env[k]);
if (missing.length) {
  console.error(`Missing settings in .env: ${missing.join(', ')}`);
  process.exit(1);
}

const app = createApp({
  client: twilio(env.TWILIO_ACCOUNT_SID, env.TWILIO_AUTH_TOKEN),
  config: {
    phones: parsePhones(env.ROOM_PHONES),
    publicUrl: env.PUBLIC_URL.replace(/\/+$/, ''),
    authToken: env.TWILIO_AUTH_TOKEN,
    fromNumber: env.TWILIO_NUMBER,
    gmPhone: env.GM_PHONE,
    gmPassword: env.GM_PASSWORD,
  },
});
const port = env.PORT || 3000;
app.listen(port, () => console.log(`Control panel: http://localhost:${port}`));
