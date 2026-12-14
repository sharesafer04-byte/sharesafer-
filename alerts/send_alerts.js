'use strict';
// Scheduled scan: fetch Yahoo data, compute the app's signals, and send FCM push
// alerts when a stock's command CHANGES. Runs on GitHub Actions (no Cloud Functions / Blaze).
const fs = require('fs');
const path = require('path');
const admin = require('firebase-admin');
const { analyze } = require('./signals');

const FORCE_TEST = process.env.FORCE_TEST === 'true';
const IGNORE_MARKET_HOURS = process.env.IGNORE_MARKET_HOURS === 'true' || FORCE_TEST;
const CHANNEL_ID = 'share_safer_channel';

const LABEL = {
  BUY: '🟢 BUY SETUP',
  SELL: '🔴 SELL / AVOID',
  HOLD: '🟡 HOLD / WAIT',
  WAIT: '⚪ WAIT',
};

function isMarketWindowIST() {
  // NSE: Mon-Fri 09:15-15:30 IST. A small buffer on both sides.
  const ist = new Date(Date.now() + 5.5 * 3600 * 1000);
  const day = ist.getUTCDay(); // 0 Sun .. 6 Sat
  if (day === 0 || day === 6) return false;
  const minutes = ist.getUTCHours() * 60 + ist.getUTCMinutes();
  return minutes >= 9 * 60 + 10 && minutes <= 15 * 60 + 40;
}

function initAdmin() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw) throw new Error('FIREBASE_SERVICE_ACCOUNT secret is missing');
  let creds;
  try {
    creds = JSON.parse(raw);
  } catch (e) {
    throw new Error('FIREBASE_SERVICE_ACCOUNT is not valid JSON (paste the whole key file)');
  }
  admin.initializeApp({ credential: admin.credential.cert(creds) });
  return admin.firestore();
}

async function fetchChart(symbol) {
  const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(symbol)}?interval=1d&range=6mo`;
  const res = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0' } });
  if (!res.ok) throw new Error(`Yahoo HTTP ${res.status}`);
  const json = await res.json();
  const result = json && json.chart && json.chart.result && json.chart.result[0];
  if (!result) throw new Error('No chart result');
  return result;
}

async function getTokens(db) {
  const snap = await db.collectionGroup('deviceTokens').get();
  const seen = new Set();
  const out = [];
  snap.forEach((doc) => {
    const token = doc.get('token');
    if (typeof token === 'string' && token && !seen.has(token)) {
      seen.add(token);
      out.push({ token, ref: doc.ref });
    }
  });
  return out;
}

async function sendToAll(tokens, title, body, data = {}) {
  if (tokens.length === 0) return;
  const message = {
    notification: { title, body },
    data: { ...data, title, body },
    android: { priority: 'high', notification: { channelId: CHANNEL_ID } },
  };
  for (const t of tokens) {
    try {
      await admin.messaging().send({ ...message, token: t.token });
      console.log(`Sent: ${title}`);
    } catch (e) {
      const code = e && e.code;
      console.error(`Send failed (${code || e.message})`);
      if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token') {
        await t.ref.delete().catch(() => {});
        console.log('Removed dead token');
      }
    }
  }
}

(async () => {
  const db = initAdmin();
  const tokens = await getTokens(db);
  console.log(`Registered device tokens: ${tokens.length}`);

  if (FORCE_TEST) {
    await sendToAll(tokens, 'Share Safer AI', 'Server test: GitHub Actions alert is working ✅');
    return;
  }

  if (!IGNORE_MARKET_HOURS && !isMarketWindowIST()) {
    console.log('Outside market hours (Mon-Fri 09:15-15:30 IST). Nothing to do.');
    return;
  }

  const watchlist = JSON.parse(fs.readFileSync(path.join(__dirname, 'watchlist.json'), 'utf8'));
  const stateCol = db.collection('alertState');
  let failures = 0;

  for (const item of watchlist) {
    try {
      const result = await fetchChart(item.symbol);
      const a = analyze(result);
      if (!a) { console.log(`${item.name}: no valid price`); continue; }

      const docId = item.symbol.replace(/[^A-Za-z0-9]/g, '_');
      const ref = stateCol.doc(docId);
      const prev = (await ref.get()).get('command');
      console.log(`${item.name}: ${a.command} (RSI ${a.rsi.toFixed(0)}, price ${a.price.toFixed(2)}) prev=${prev || 'none'}`);

      // First run only records a baseline. Alerts fire on later CHANGES.
      if (prev && prev !== a.command && a.command !== 'WAIT') {
        const title = `🤖 AI Update: ${item.name}`;
        const body = `Naya command: ${LABEL[a.command]} | Price ₹${a.price.toFixed(2)} | RSI ${a.rsi.toFixed(0)}`;
        await sendToAll(tokens, title, body, { symbol: item.symbol, command: a.command });
      }
      await ref.set({ command: a.command, price: a.price, updatedAt: admin.firestore.FieldValue.serverTimestamp() });
    } catch (e) {
      failures++;
      console.error(`${item.name}: ${e.message}`);
    }
    await new Promise((r) => setTimeout(r, 700)); // be gentle with Yahoo
  }

  if (failures === watchlist.length) {
    throw new Error('All symbols failed (Yahoo may be blocking this runner).');
  }
})().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
