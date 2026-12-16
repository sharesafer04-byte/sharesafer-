'use strict';
// 24x7 assistant. Runs on GitHub Actions every 30 minutes (see assistant-24x7.yml).
// It decides by IST time which job is due and sends FCM push alerts to every registered phone:
//   premarket : Mon-Fri 08:30-09:10  global markets + Nifty levels ("aaj ka plan")
//   review    : Mon-Fri 15:35-16:45  day review + open demo trade P/L
//   shortlist : Mon-Fri 17:00-20:00  tomorrow's BUY / AVOID shortlist
//   events    : any time (night, weekend)  big move in US / Asia indices
// Each job is sent once per day (state kept in Firestore collection assistantState).
// Informational only. No orders are placed.
const fs = require('fs');
const path = require('path');
const admin = require('firebase-admin');
const { analyze } = require('./signals');

const CHANNEL_ID = 'share_safer_channel';
const FORCE_JOB = (process.env.FORCE_JOB || '').trim().replace(/^none$/i, '');
const EVENT_THRESHOLD = Number(process.env.EVENT_THRESHOLD) > 0 ? Number(process.env.EVENT_THRESHOLD) : 2;

const GLOBAL = [
  { name: 'S&P 500', symbol: '^GSPC', region: 'US' },
  { name: 'Nasdaq', symbol: '^IXIC', region: 'US' },
  { name: 'Dow', symbol: '^DJI', region: 'US' },
  { name: 'Nikkei', symbol: '^N225', region: 'Asia' },
  { name: 'Hang Seng', symbol: '^HSI', region: 'Asia' },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------- time helpers (IST) ----------
function istParts(nowMs = Date.now()) {
  const ist = new Date(nowMs + 5.5 * 3600 * 1000);
  const day = ist.getUTCDay(); // 0 Sun .. 6 Sat
  const minutes = ist.getUTCHours() * 60 + ist.getUTCMinutes();
  const dateKey = ist.toISOString().slice(0, 10);
  return { day, minutes, dateKey, weekday: day >= 1 && day <= 5 };
}

function dueJobs(parts) {
  const jobs = [];
  if (parts.weekday && parts.minutes >= 8 * 60 + 30 && parts.minutes <= 9 * 60 + 10) jobs.push('premarket');
  if (parts.weekday && parts.minutes >= 15 * 60 + 35 && parts.minutes <= 16 * 60 + 45) jobs.push('review');
  if (parts.weekday && parts.minutes >= 17 * 60 && parts.minutes <= 20 * 60) jobs.push('shortlist');
  jobs.push('events');
  return jobs;
}

// ---------- firebase ----------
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

async function getTokens(db) {
  const snap = await db.collectionGroup('deviceTokens').get();
  const seen = new Set();
  const out = [];
  snap.forEach((doc) => {
    const token = doc.get('token');
    if (typeof token === 'string' && token && !seen.has(token)) {
      seen.add(token);
      out.push({ token, ref: doc.ref, holdings: doc.get('holdings') || {} });
    }
  });
  return out;
}

async function sendOne(t, title, body, data = {}) {
  const message = {
    token: t.token,
    notification: { title, body },
    data: { ...data, title, body },
    android: { priority: 'high', notification: { channelId: CHANNEL_ID } },
  };
  try {
    await admin.messaging().send(message);
    console.log(`Sent: ${title}`);
    return true;
  } catch (e) {
    const code = e && e.code;
    console.error(`Send failed (${code || (e && e.message)})`);
    if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token') {
      await t.ref.delete().catch(() => {});
      console.log('Removed dead token');
    }
    return false;
  }
}

async function sendAll(tokens, title, body, data = {}) {
  let ok = 0;
  for (const t of tokens) {
    if (await sendOne(t, title, body, data)) ok++;
  }
  return ok;
}

// ---------- market data ----------
async function fetchChart(symbol, range = '6mo') {
  const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(symbol)}?interval=1d&range=${range}`;
  const res = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0' } });
  if (!res.ok) throw new Error(`Yahoo HTTP ${res.status} for ${symbol}`);
  const json = await res.json();
  const result = json && json.chart && json.chart.result && json.chart.result[0];
  if (!result) throw new Error(`No chart result for ${symbol}`);
  return result;
}

// Last two valid daily closes -> % move, plus the date of the latest candle.
function moveOf(result) {
  const ts = result.timestamp || [];
  const q = (result.indicators && result.indicators.quote && result.indicators.quote[0]) || {};
  const closes = q.close || [];
  const pairs = [];
  for (let i = 0; i < closes.length; i++) {
    if (typeof closes[i] === 'number' && closes[i] > 0 && typeof ts[i] === 'number') pairs.push({ ts: ts[i], close: closes[i] });
  }
  if (pairs.length < 2) return null;
  const last = pairs[pairs.length - 1];
  const prev = pairs[pairs.length - 2];
  const live = result.meta && result.meta.regularMarketPrice;
  const cur = typeof live === 'number' && live > 0 ? live : last.close;
  return {
    price: cur,
    prevClose: prev.close,
    pct: ((cur - prev.close) / prev.close) * 100,
    dateKey: new Date(last.ts * 1000).toISOString().slice(0, 10),
  };
}

// Classic pivot levels from the latest completed daily candle.
function pivotLevels(result) {
  const q = (result.indicators && result.indicators.quote && result.indicators.quote[0]) || {};
  const h = q.high || [];
  const l = q.low || [];
  const c = q.close || [];
  for (let i = c.length - 1; i >= 0; i--) {
    if ([h[i], l[i], c[i]].every((v) => typeof v === 'number' && v > 0)) {
      const p = (h[i] + l[i] + c[i]) / 3;
      return { support: 2 * p - h[i], resistance: 2 * p - l[i] };
    }
  }
  return null;
}

const fmtMoney = (n) => `${n >= 0 ? '+' : '-'}₹${Math.abs(n).toFixed(0)}`;
const fmtPct = (n) => `${n >= 0 ? '+' : ''}${n.toFixed(1)}%`;

async function globalMoves() {
  const out = [];
  for (const g of GLOBAL) {
    try {
      const m = moveOf(await fetchChart(g.symbol, '5d'));
      if (m) out.push({ ...g, ...m });
    } catch (e) {
      console.error(`${g.name}: ${e.message}`);
    }
    await sleep(500);
  }
  return out;
}

// ---------- jobs: each returns true when it sent something ----------
async function jobPremarket(tokens) {
  const moves = await globalMoves();
  if (moves.length === 0) throw new Error('No global data for premarket plan');
  const us = moves.filter((m) => m.region === 'US');
  const asia = moves.filter((m) => m.region === 'Asia');
  const usAvg = us.length ? us.reduce((s, m) => s + m.pct, 0) / us.length : 0;
  let bias = 'Mixed / flat sanket, apna plan follow karo.';
  if (us.length && usAvg >= 0.5) bias = 'US positive, NIFTY gap-up ke chance.';
  else if (us.length && usAvg <= -0.5) bias = 'US negative, NIFTY gap-down ke chance, caution.';

  const parts = [];
  if (us.length) parts.push('US: ' + us.map((m) => `${m.name} ${fmtPct(m.pct)}`).join(', '));
  if (asia.length) parts.push('Asia: ' + asia.map((m) => `${m.name} ${fmtPct(m.pct)}`).join(', '));
  let levels = '';
  try {
    const lv = pivotLevels(await fetchChart('^NSEI', '1mo'));
    if (lv) levels = ` NIFTY levels: support ${lv.support.toFixed(0)}, resistance ${lv.resistance.toFixed(0)}.`;
  } catch (e) {
    console.error(`NIFTY levels: ${e.message}`);
  }
  const body = `${parts.join(' | ')}. ${bias}${levels}`;
  return (await sendAll(tokens, '🌅 Aaj ka plan', body, { kind: 'premarket' })) > 0;
}

async function jobReview(tokens) {
  const idx = [];
  for (const it of [{ name: 'NIFTY', symbol: '^NSEI' }, { name: 'BANK NIFTY', symbol: '^NSEBANK' }]) {
    try {
      const m = moveOf(await fetchChart(it.symbol, '5d'));
      if (m) idx.push(`${it.name} ${fmtPct(m.pct)}`);
    } catch (e) {
      console.error(`${it.name}: ${e.message}`);
    }
    await sleep(500);
  }
  if (idx.length === 0) throw new Error('No index data for day review');

  const cache = {};
  let sent = 0;
  for (const t of tokens) {
    const hs = Object.values(t.holdings || {}).filter((h) => h && h.symbol);
    let tail = 'Koi open demo trade nahi.';
    if (hs.length > 0) {
      let pl = 0;
      let counted = 0;
      for (const h of hs) {
        try {
          if (cache[h.symbol] === undefined) {
            const r = await fetchChart(h.symbol, '5d');
            const p = r && r.meta && r.meta.regularMarketPrice;
            cache[h.symbol] = typeof p === 'number' && p > 0 ? p : null;
            await sleep(500);
          }
          if (cache[h.symbol]) {
            pl += (cache[h.symbol] - (Number(h.avg) || 0)) * (Number(h.qty) || 0);
            counted++;
          }
        } catch (e) {
          console.error(`Review ${h.symbol}: ${e.message}`);
        }
      }
      if (counted > 0) tail = `Open demo trades: ${hs.length} | Unrealized P/L: ${fmtMoney(pl)}.`;
    }
    if (await sendOne(t, '🌆 Din ka review', `${idx.join(', ')}. ${tail}`, { kind: 'review' })) sent++;
  }
  return sent > 0;
}

async function jobShortlist(tokens) {
  const watchlist = JSON.parse(fs.readFileSync(path.join(__dirname, 'watchlist.json'), 'utf8'));
  const buys = [];
  const avoid = [];
  let okCount = 0;
  for (const item of watchlist) {
    try {
      const a = analyze(await fetchChart(item.symbol));
      if (a) {
        okCount++;
        if (a.command === 'BUY') buys.push(`${item.name} (RSI ${a.rsi.toFixed(0)})`);
        if (a.command === 'SELL') avoid.push(item.name);
      }
    } catch (e) {
      console.error(`${item.name}: ${e.message}`);
    }
    await sleep(700);
  }
  if (okCount === 0) throw new Error('No data for shortlist');
  let body = buys.length ? `Kal ke BUY setup: ${buys.join(', ')}.` : 'Kal koi clear BUY setup nahi, wait karo.';
  if (avoid.length) body += ` Avoid: ${avoid.join(', ')}.`;
  return (await sendAll(tokens, '🌙 Kal ka shortlist', body, { kind: 'shortlist' })) > 0;
}

// Big move in US / Asia indices (night and weekend alerts). Deduped per index per trading date.
async function jobEvents(tokens, state, mark) {
  const moves = await globalMoves();
  let any = false;
  for (const m of moves) {
    if (Math.abs(m.pct) < EVENT_THRESHOLD) continue;
    const key = `event:${m.symbol}:${m.dateKey}`;
    if (!FORCE_JOB && state.has(key)) continue;
    const down = m.pct < 0;
    const title = `${down ? '⚠️' : '📈'} ${m.name} ${fmtPct(m.pct)}`;
    const body = down
      ? `${m.name} me badi giravat. NIFTY / BANK NIFTY pe gap-down ka risk, naya trade sochke lo.`
      : `${m.name} me tez uchaal. NIFTY pe positive sanket, lekin gap-up me jaldbaazi mat karo.`;
    if ((await sendAll(tokens, title, body, { kind: 'event', symbol: m.symbol })) > 0) {
      any = true;
      await mark(key);
    }
  }
  return any;
}

// ---------- main ----------
async function main() {
  const db = initAdmin();
  const tokens = await getTokens(db);
  console.log(`Registered device tokens: ${tokens.length}`);
  if (tokens.length === 0) {
    console.log('No phones registered. Nothing to do.');
    return;
  }

  const parts = istParts();
  const stateRef = db.collection('assistantState').doc(parts.dateKey);
  const snap = await stateRef.get();
  const state = new Set((snap.exists && snap.get('sent')) || []);
  const mark = async (key) => {
    state.add(key);
    await stateRef.set({ sent: admin.firestore.FieldValue.arrayUnion(key) }, { merge: true });
  };

  const valid = ['premarket', 'review', 'shortlist', 'events'];
  if (FORCE_JOB && !valid.includes(FORCE_JOB)) throw new Error(`FORCE_JOB must be one of: ${valid.join(', ')}`);
  const jobs = FORCE_JOB ? [FORCE_JOB] : dueJobs(parts);
  console.log(`IST ${parts.dateKey} ${Math.floor(parts.minutes / 60)}:${String(parts.minutes % 60).padStart(2, '0')} | jobs: ${jobs.join(', ')}`);

  const runners = { premarket: jobPremarket, review: jobReview, shortlist: jobShortlist };
  for (const job of jobs) {
    try {
      if (job === 'events') {
        await jobEvents(tokens, state, mark);
        continue;
      }
      const key = `job:${job}`;
      if (!FORCE_JOB && state.has(key)) {
        console.log(`${job}: already sent today`);
        continue;
      }
      if (await runners[job](tokens)) {
        if (!FORCE_JOB) await mark(key);
      }
    } catch (e) {
      // A failed job is retried on the next run (every 30 min) while its time window is open.
      console.error(`${job} failed: ${e && e.message}`);
    }
  }
}

if (require.main === module) {
  main().catch((e) => {
    console.error(e && e.message);
    process.exit(1);
  });
}

module.exports = { main, istParts, dueJobs, moveOf, pivotLevels, fmtPct };
